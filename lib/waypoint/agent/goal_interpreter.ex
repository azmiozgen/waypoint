defmodule Waypoint.Agent.GoalInterpreter do
  @moduledoc """
  Agent feature: turns a free-text goal ("build a realtime chat app in Elixir") into
  required skills with target levels and a reason for each.

  The model works from the Proxify skill graph's names and may propose skills the graph
  lacks (Elixir, Phoenix), which become custom skills. If the call fails for any reason,
  `Waypoint.Agent.GoalMatcher` interprets the goal offline instead.
  """

  import Waypoint.LLM.Schema

  alias Waypoint.Agent
  alias Waypoint.Agent.{GoalMatcher, Outcome, Text}
  alias Waypoint.Profiles
  alias Waypoint.Profiles.Profile
  alias Waypoint.Skills
  alias Waypoint.Skills.{Catalog, Graph}

  @max_requirements 15

  @system """
  You are a senior engineering mentor. A developer tells you their goal: a role, a
  project or a new stack. You decide which skills that goal needs and at what level,
  so a planner can compute the gap from what they already know.

  Levels: 1 aware, 2 beginner, 3 practitioner (can build real things), 4 proficient
  (production quality), 5 expert. Ask for the level the goal genuinely needs, not the
  maximum.

  Use skill names exactly as written in the provided skill list whenever one fits. Only
  name a skill outside the list when the goal needs something the list lacks (for
  example a language or framework it does not include); keep such names short and
  canonical ("Elixir", "Phoenix"). Return between 4 and 12 skills, most important first,
  each with a one-sentence reason addressed to the developer. The summary is at most two
  short sentences (under 250 characters).
  """

  # Requirements come first, so the summary sums up the list rather than the list
  # stretching to fit a summary. Each requirement names its skill before its reason.
  @schema object(
            requirements:
              array(
                object(skill: string(), level: integer_enum(Enum.to_list(1..5)), why: string())
              ),
            summary: string()
          )

  @type result :: %{
          summary: String.t(),
          requirements: [%{name: String.t(), level: 1..5, why: String.t()}]
        }

  @doc "Interprets the profile's goal text, with the LLM if it can, offline if not."
  @spec interpret(Profile.t()) :: Outcome.t(result())
  def interpret(%Profile{} = profile) do
    graph = Skills.graph()

    case Agent.call("interpret_goal", profile.id, request(profile, graph), &validate/1) do
      {:ok, result} -> Outcome.agent(result)
      {:error, error} -> Outcome.fallback(GoalMatcher.match(profile.goal_text, graph), error)
    end
  end

  @doc "The LLM request that interprets the profile's goal."
  @spec request(Profile.t(), Graph.t()) :: Waypoint.LLM.request()
  def request(%Profile{} = profile, graph \\ Skills.graph()) do
    %{system: @system, prompt: prompt(profile, graph), schema: @schema, max_tokens: 4_000}
  end

  @doc """
  Stores an interpretation as the profile's goal requirements, creating custom skills
  for names outside the graph.

  An offline fallback never replaces an earlier AI interpretation: a failed retry would
  otherwise swap a good answer for a keyword match. It returns `{:kept, profile}` and
  changes nothing.
  """
  @spec save(Profile.t(), Outcome.t(result())) :: {:ok | :kept, Profile.t()}
  def save(%Profile{} = profile, %Outcome{source: :fallback} = outcome) do
    if Enum.any?(profile.requirements, &(&1.source == "agent")),
      do: {:kept, profile},
      else: store(profile, outcome)
  end

  def save(%Profile{} = profile, %Outcome{} = outcome), do: store(profile, outcome)

  @doc "The outcome to report when `save/2` kept the earlier interpretation."
  @spec kept(Outcome.t(result())) :: Outcome.t(result())
  def kept(%Outcome{} = outcome) do
    %{outcome | result: %{outcome.result | summary: "Kept your earlier AI interpretation."}}
  end

  defp store(profile, %Outcome{source: source, result: result}) do
    requirements =
      for %{name: name, level: level, why: why} <- result.requirements,
          {:ok, skill} <- [Skills.find_or_create_skill(name)] do
        %{skill_id: skill.id, target_level: level, rationale: why}
      end

    Profiles.replace_goal_requirements(
      profile,
      if(source == :agent, do: "agent", else: "template"),
      requirements
    )
  end

  @doc false
  def validate(%{"summary" => summary, "requirements" => [_ | _] = requirements})
      when is_binary(summary) do
    requirements
    |> Enum.take(@max_requirements)
    |> Enum.reduce_while([], fn
      %{"skill" => skill, "level" => level, "why" => why}, acc
      when is_binary(skill) and level in 1..5 and is_binary(why) ->
        case String.trim(skill) do
          name when name == "" or byte_size(name) > 60 ->
            {:halt, {:error, "invalid skill name #{inspect(String.slice(name, 0, 60))}"}}

          name ->
            {:cont, [%{name: name, level: level, why: Text.clip(why, 300)} | acc]}
        end

      other, _acc ->
        {:halt, {:error, "invalid requirement #{other |> inspect() |> String.slice(0, 120)}"}}
    end)
    |> case do
      {:error, _} = error ->
        error

      parsed ->
        {:ok,
         %{
           summary: Text.clip(summary, 300),
           requirements: parsed |> Enum.reverse() |> Enum.uniq_by(&String.downcase(&1.name))
         }}
    end
  end

  def validate(_data), do: {:error, "missing summary or requirements"}

  defp prompt(profile, graph) do
    skills =
      graph.skills
      |> Map.values()
      |> Enum.filter(&(not &1.custom or &1.name in Catalog.extra_skills()))
      |> Enum.map_join(", ", & &1.name)

    """
    Developer: #{profile.title || "software developer"}, #{profile.years_experience} years of experience.
    Current skills: #{current_skills(profile)}
    Goal type: #{profile.goal_kind}
    Goal: #{profile.goal_text}

    Skill list (use these exact names when one fits):
    #{skills}
    """
  end

  defp current_skills(%Profile{skills: []}), do: "none listed"

  defp current_skills(%Profile{skills: skills}) do
    Enum.map_join(skills, ", ", fn %{skill: skill, level: level} ->
      "#{skill.name} (#{Catalog.level_label(level)})"
    end)
  end
end
