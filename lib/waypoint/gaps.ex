defmodule Waypoint.Gaps do
  @moduledoc """
  Gap analysis: which skills the goal needs that the developer doesn't have yet, at what
  level, and roughly how long each one takes.

  Pure functions over a `Waypoint.Skills.Graph`, so they are easy to test and the
  same code serves the UI, the JSON API and the planner.
  """

  alias Waypoint.Gaps.{Analysis, Item}
  alias Waypoint.Profiles
  alias Waypoint.Profiles.Profile
  alias Waypoint.Skills
  alias Waypoint.Skills.{Catalog, Graph}

  @source_order %{"user" => 0, "agent" => 1, "template" => 2, "prerequisite" => 3}

  @typedoc "A goal requirement, as stored on the profile or built in tests."
  @type requirement :: %{
          required(:skill_id) => pos_integer(),
          required(:target_level) => 1..5,
          required(:source) => String.t(),
          optional(:rationale) => String.t() | nil,
          optional(:id) => pos_integer() | nil
        }

  @doc "Runs the gap analysis for a profile with preloaded skills and requirements."
  @spec for_profile(Profile.t(), Graph.t()) :: Analysis.t()
  def for_profile(%Profile{} = profile, graph \\ Skills.graph()) do
    excluded =
      for requirement <- profile.requirements, requirement.removed, into: MapSet.new() do
        requirement.skill_id
      end

    analyze(
      graph,
      Profiles.known_levels(profile),
      Profiles.active_requirements(profile),
      excluded
    )
  end

  @doc """
  Expands `requirements` with their prerequisites (unless the user removed them, listed
  in `excluded`) and compares the result with what the developer knows.

  A prerequisite is needed one level below the skill that builds on it, between
  aware (1) and practitioner (3): Kubernetes at 3 needs Docker at 2.
  """
  @spec analyze(Graph.t(), %{pos_integer() => 1..5}, [requirement()], MapSet.t()) ::
          Analysis.t()
  def analyze(graph, known_levels, requirements, excluded \\ MapSet.new()) do
    targets =
      Map.new(requirements, fn requirement ->
        {requirement.skill_id,
         %{
           target_level: requirement.target_level,
           source: requirement.source,
           rationale: Map.get(requirement, :rationale),
           requirement_id: Map.get(requirement, :id),
           required_by: []
         }}
      end)

    targets =
      Enum.reduce(Map.keys(targets), targets, &add_prerequisites(graph, &1, &2, excluded))

    {gaps, covered} =
      targets
      |> Enum.map(fn {skill_id, target} -> to_item(graph, known_levels, skill_id, target) end)
      |> Enum.sort_by(&{@source_order[&1.source], &1.skill_name})
      |> Enum.split_with(&(&1.current_level < &1.target_level))

    %Analysis{gaps: gaps, covered: covered, total_minutes: Enum.sum_by(gaps, & &1.minutes)}
  end

  @doc "Estimated minutes to take a skill from `level - 1` to `level`, after transfer."
  @spec level_minutes(Graph.t(), pos_integer(), 1..5, Graph.transfer() | nil) ::
          pos_integer()
  def level_minutes(graph, skill_id, level, transfer) do
    discount = if transfer, do: transfer.discount, else: 0.0
    minutes = Catalog.hours_for(Graph.name(graph, skill_id), level) * 60 * (1 - discount)

    # Round to 5 minutes: estimates are rough, false precision would suggest otherwise.
    max(5, round(minutes / 5) * 5)
  end

  defp add_prerequisites(graph, skill_id, targets, excluded) do
    %{target_level: level} = Map.fetch!(targets, skill_id)
    needed = level |> Kernel.-(1) |> max(1) |> min(3)
    dependent = Graph.name(graph, skill_id)

    graph
    |> Graph.prerequisites(skill_id)
    |> Enum.reject(&MapSet.member?(excluded, &1))
    |> Enum.reduce(targets, fn prerequisite_id, acc ->
      case Map.fetch(acc, prerequisite_id) do
        {:ok, %{target_level: existing} = target} when existing >= needed ->
          Map.put(acc, prerequisite_id, add_dependent(target, dependent))

        {:ok, target} ->
          acc
          |> Map.put(prerequisite_id, %{add_dependent(target, dependent) | target_level: needed})
          |> then(&add_prerequisites(graph, prerequisite_id, &1, excluded))

        :error ->
          target = %{
            target_level: needed,
            source: "prerequisite",
            rationale: nil,
            requirement_id: nil,
            required_by: [dependent]
          }

          acc
          |> Map.put(prerequisite_id, target)
          |> then(&add_prerequisites(graph, prerequisite_id, &1, excluded))
      end
    end)
  end

  defp add_dependent(%{required_by: names} = target, name) do
    if name in names, do: target, else: %{target | required_by: names ++ [name]}
  end

  defp to_item(graph, known_levels, skill_id, target) do
    current = Map.get(known_levels, skill_id, 0)
    transfer = Graph.transfer(graph, skill_id, known_levels)

    minutes =
      if current < target.target_level do
        Enum.sum_by((current + 1)..target.target_level//1, fn level ->
          level_minutes(graph, skill_id, level, transfer)
        end)
      else
        0
      end

    %Item{
      skill_id: skill_id,
      skill_name: Graph.name(graph, skill_id),
      current_level: current,
      target_level: target.target_level,
      source: target.source,
      rationale: target.rationale,
      requirement_id: target.requirement_id,
      required_by: target.required_by,
      transfer: transfer,
      minutes: minutes
    }
  end
end
