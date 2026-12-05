defmodule Waypoint.Agent.Coach do
  @moduledoc """
  Agent feature: a coach the developer can argue with about their path.

  The developer writes "I'd rather start with Elixir" or "I already know Docker"; the
  coach answers in a few sentences, pushes back when the request fights a prerequisite,
  and proposes changes from the fixed set in `Waypoint.Agent.Coach.Change`. Nothing
  changes until the developer applies a proposal, and applying goes through the profile
  context, so the path is rebuilt as a new version that says what changed.

  On failure, `Waypoint.Agent.Coach.Offline` reads the same intents from keywords.
  """

  import Waypoint.LLM.Schema

  alias Waypoint.Agent
  alias Waypoint.Agent.{Outcome, Text}
  alias Waypoint.Agent.Coach.{Change, Offline}
  alias Waypoint.{Gaps, Paths}
  alias Waypoint.Paths.LearningPath
  alias Waypoint.Profiles.Profile
  alias Waypoint.Skills
  alias Waypoint.Skills.{Catalog, Graph}

  @max_changes 3
  @history_turns 6

  @system """
  You are the learning coach inside Waypoint, an app that plans a developer's learning
  path. A planner builds the path from their skills and goal: each step takes one skill
  up one level, prerequisites always come first, and otherwise steps spiral (every
  skill's basics early, depth in rounds). Skills the developer puts first ("focus") move
  to the front together with the prerequisites they need.

  The developer will push back: ask to start with something, say they already know
  something, drop or add a skill, or ask why the order is what it is. Reply in at most
  three short sentences, to "you". Be direct and specific to their path. If a request
  fights a prerequisite, say so and say what will happen. If they only ask a question,
  answer it and propose no changes.

  Your changes appear as buttons the developer clicks to apply, so never say a change
  is done; say what will happen when they apply it. Propose only changes they asked
  for or clearly agreed to, at most three:
  - focus: put this skill first. unfocus: stop putting it first.
  - set_skill_level: they already know the skill at this level (1 aware, 2 beginner,
    3 practitioner, 4 proficient, 5 expert); 0 removes it from their skills.
  - add_to_goal: add the skill to the goal at this target level.
  - remove_from_goal: drop the skill from the goal.
  - set_target: change the target level of a skill already in the goal.
  Use skill names exactly as they appear in the context. Level is 0 for focus, unfocus
  and remove_from_goal.
  """

  # The reply comes first: the coach makes its case, then commits to changes.
  @schema object(
            reply: string(),
            changes:
              array(
                object(
                  action: string_enum(Change.actions()),
                  skill: string(),
                  level: integer_enum(Enum.to_list(0..5))
                )
              )
          )

  @type turn :: %{role: :user | :coach, text: String.t()}
  @type result :: %{reply: String.t(), changes: [Change.t()]}

  @doc "Answers `message`, with the conversation so far as context."
  @spec ask(Profile.t(), LearningPath.t() | nil, String.t(), [turn()]) :: Outcome.t(result())
  def ask(%Profile{} = profile, path, message, history \\ []) do
    graph = Skills.graph()
    request = request(profile, path, message, history, graph)

    case Agent.call("coach", profile.id, request, &validate(&1, graph)) do
      {:ok, result} -> Outcome.agent(result)
      {:error, error} -> Outcome.fallback(Offline.propose(message, graph), error)
    end
  end

  @doc "The LLM request for one coach turn."
  @spec request(Profile.t(), LearningPath.t() | nil, String.t(), [turn()], Graph.t()) ::
          Waypoint.LLM.request()
  def request(%Profile{} = profile, path, message, history, graph \\ Skills.graph()) do
    %{
      system: @system,
      prompt: prompt(profile, path, message, history, graph),
      schema: @schema,
      max_tokens: 3_000
    }
  end

  @doc false
  def validate(%{"reply" => reply, "changes" => changes}, graph)
      when is_binary(reply) and is_list(changes) do
    case String.trim(reply) do
      "" ->
        {:error, "empty reply"}

      reply ->
        parsed =
          changes
          |> Enum.flat_map(&parse_change(&1, graph))
          |> Enum.uniq_by(&{&1.action, &1.skill_id || &1.skill_name})
          |> Enum.take(@max_changes)

        {:ok, %{reply: Text.clip(reply, 600), changes: parsed}}
    end
  end

  def validate(_data, _graph), do: {:error, "missing reply or changes"}

  defp parse_change(%{"action" => action, "skill" => skill, "level" => level}, graph)
       when is_binary(skill) and is_integer(level) do
    name = String.trim(skill)

    {id, name} =
      case Graph.lookup(graph, name) do
        {:ok, id} -> {id, Graph.name(graph, id)}
        :error -> {nil, name}
      end

    with true <- name != "" and String.length(name) <= 60,
         {:ok, change} <- Change.new(action, id, name, level) do
      [change]
    else
      _ -> []
    end
  end

  defp parse_change(_other, _graph), do: []

  defp prompt(profile, path, message, history, graph) do
    analysis = Gaps.for_profile(profile, graph)

    known =
      Enum.map_join(profile.skills, ", ", &"#{&1.skill.name} #{&1.level}") |> default("none")

    gaps =
      analysis.gaps
      |> Enum.map_join("\n", fn item ->
        "- #{item.skill_name}: #{item.current_level} -> #{item.target_level} (#{item.source})"
      end)
      |> default("none")

    focus =
      profile.focus_skill_ids
      |> Enum.flat_map(&if(Map.has_key?(graph.skills, &1), do: [Graph.name(graph, &1)], else: []))
      |> Enum.join(", ")
      |> default("none")

    upcoming =
      case path do
        %LearningPath{steps: steps} ->
          steps
          |> Enum.filter(&(&1.status == "todo"))
          |> Enum.take(15)
          |> Enum.with_index(1)
          |> Enum.map_join("\n", fn {step, n} ->
            "#{n}. #{step.skill.name} to #{step.level} (#{Catalog.level_label(step.level)}), " <>
              "#{step.estimated_minutes} min"
          end)
          |> default("none")

        nil ->
          "none"
      end

    pace =
      case path do
        %LearningPath{} = path ->
          progress = Paths.progress(path, profile)
          pace = Paths.pace(progress, profile)

          "#{progress.done} of #{progress.total} steps done, " <>
            "#{div(progress.remaining_minutes, 60)} h left at " <>
            "#{div(profile.weekly_minutes, 60)} h a week, finishing around #{progress.eta}; " <>
            "target #{pace.target || "none"} (#{pace.status})"

        nil ->
          "no path yet"
      end

    conversation =
      history
      |> Enum.take(-@history_turns)
      |> Enum.map_join("\n", fn %{role: role, text: text} ->
        "#{if role == :user, do: "Developer", else: "Coach"}: #{text}"
      end)
      |> default("(new conversation)")

    """
    Goal: #{profile.goal_text || goal_title(profile)}
    Skills (name level): #{known}
    Goal gaps (skill: now -> target, source):
    #{gaps}
    Put first: #{focus}
    Pace: #{pace}
    Next steps on the path:
    #{upcoming}

    Conversation so far:
    #{conversation}

    Developer: #{message}
    """
  end

  defp default("", fallback), do: fallback
  defp default(text, _fallback), do: text

  defp goal_title(profile) do
    case Catalog.goal(profile.goal_template) do
      nil -> "not stated"
      goal -> goal.title
    end
  end
end
