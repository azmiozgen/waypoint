defmodule Waypoint.Agent.StepTailor do
  @moduledoc """
  Agent feature: rewrites the next steps of a path for this developer.

  Generic steps say "Golang: fundamentals". Tailored steps name the concepts that
  matter, bridge from skills the developer already has ("goroutines vs Python's
  asyncio"), and give an exercise that fits the step's time. On failure the generic text
  simply stays; nothing else depends on tailoring.
  """

  alias Waypoint.Agent
  alias Waypoint.Agent.Outcome
  alias Waypoint.Paths
  alias Waypoint.Paths.LearningPath
  alias Waypoint.Profiles.Profile
  alias Waypoint.Skills.Catalog

  @system """
  You are a senior engineering mentor writing a developer's next learning steps. Each
  step takes one skill up one level within the estimated time.

  For every step, write:
  - title: at most 60 characters, specific to what this step covers.
  - body: 2 to 4 sentences. Name the concrete concepts to learn. When the developer
    already knows a related skill, explain the bridge from it (what carries over, what
    is different). Plain prose, no lists, no links or URLs.
  - exercise: one concrete task they can finish within the estimated time, with a
    clear "done when".

  Write to the developer as "you". Return exactly one entry per step id you were given.
  """

  @schema %{
    "type" => "object",
    "properties" => %{
      "steps" => %{
        "type" => "array",
        "items" => %{
          "type" => "object",
          "properties" => %{
            "id" => %{"type" => "integer"},
            "title" => %{"type" => "string"},
            "body" => %{"type" => "string"},
            "exercise" => %{"type" => "string"}
          },
          "required" => ["id", "title", "body", "exercise"],
          "additionalProperties" => false
        }
      }
    },
    "required" => ["steps"],
    "additionalProperties" => false
  }

  @doc """
  Tailors up to `limit` upcoming steps that still have generic text. The result is the
  number of steps updated (0 on fallback).
  """
  @spec tailor(Profile.t(), LearningPath.t(), pos_integer()) :: Outcome.t(non_neg_integer())
  def tailor(%Profile{} = profile, %LearningPath{} = path, limit \\ 6) do
    case pending_steps(path, limit) do
      [] ->
        Outcome.agent(0)

      steps ->
        request = %{
          system: @system,
          prompt: prompt(profile, steps),
          schema: @schema,
          max_tokens: 8_000
        }

        ids = MapSet.new(steps, & &1.id)

        case Agent.call("tailor_steps", profile.id, request, &validate(&1, ids)) do
          {:ok, entries} -> Outcome.agent(Paths.apply_tailoring(path, entries))
          {:error, error} -> Outcome.fallback(0, error)
        end
    end
  end

  @doc "Steps that `tailor/3` would rewrite next."
  @spec pending_steps(LearningPath.t(), pos_integer()) :: [Paths.Step.t()]
  def pending_steps(%LearningPath{steps: steps}, limit) do
    steps
    |> Enum.filter(&(&1.status == "todo" and not &1.tailored))
    |> Enum.take(limit)
  end

  @doc false
  def validate(%{"steps" => entries}, ids) when is_list(entries) do
    valid =
      for %{"id" => id, "title" => title, "body" => body, "exercise" => exercise} <- entries,
          MapSet.member?(ids, id),
          Enum.all?([title, body, exercise], &(is_binary(&1) and String.trim(&1) != "")),
          into: %{} do
        {id,
         %{
           title: title |> String.trim() |> String.slice(0, 120),
           body: body |> String.trim() |> String.slice(0, 2_000),
           exercise: exercise |> String.trim() |> String.slice(0, 1_000)
         }}
      end

    if map_size(valid) == 0,
      do: {:error, "no usable step in the answer"},
      else: {:ok, valid}
  end

  def validate(_data, _ids), do: {:error, "missing steps"}

  defp prompt(profile, steps) do
    known =
      Enum.map_join(profile.skills, ", ", fn %{skill: skill, level: level} ->
        "#{skill.name} (#{Catalog.level_label(level)})"
      end)

    step_lines =
      Enum.map_join(steps, "\n", fn step ->
        note = if step.transfer_note, do: " Note: #{step.transfer_note}", else: ""

        "- id #{step.id}: #{step.skill.name}, reach level #{step.level} " <>
          "(#{Catalog.level_label(step.level)}), about #{step.estimated_minutes} minutes." <> note
      end)

    """
    Developer: #{profile.title || "software developer"}, #{profile.years_experience} years of experience.
    Already knows: #{if known == "", do: "nothing listed", else: known}
    Goal: #{profile.goal_text || goal_title(profile)}

    Steps to write:
    #{step_lines}
    """
  end

  defp goal_title(profile) do
    case Catalog.goal(profile.goal_template) do
      nil -> "not stated"
      goal -> goal.title
    end
  end
end
