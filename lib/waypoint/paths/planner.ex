defmodule Waypoint.Paths.Planner do
  @moduledoc """
  Turns a gap analysis into an ordered list of steps. Pure and deterministic, so the
  path exists whether or not the LLM is reachable.

  Each skill becomes one step per level it has to climb. Steps are ordered by a
  topological sort (Kahn's algorithm) over two kinds of dependency: a step needs the
  previous level of its own skill, and the matching level of each prerequisite (Docker
  "build something real" needs Linux "fundamentals").

  Among the steps that are ready, the lowest level goes first, then the skill that
  unlocks the most others, then the quickest. That gives a spiral: every skill,
  including the core of the goal, gets its orientation early, and depth builds in rounds
  instead of the goal's main skill waiting behind every foundation.

  The developer can override that with `focus`: steps of focused skills, and every step
  they depend on, come before the rest (prerequisites still first). Focus order among
  several skills is the order given.
  """

  alias Waypoint.Gaps
  alias Waypoint.Gaps.{Analysis, Item}
  alias Waypoint.Paths.StepText
  alias Waypoint.Skills.Graph

  @type planned_step :: %{
          skill_id: pos_integer(),
          skill_name: String.t(),
          level: 1..5,
          estimated_minutes: pos_integer(),
          title: String.t(),
          body: String.t(),
          exercise: String.t(),
          transfer_note: String.t() | nil
        }

  @spec plan(Graph.t(), Analysis.t(), [pos_integer()]) :: [planned_step()]
  def plan(graph, %Analysis{gaps: gaps}, focus \\ []) do
    items = Map.new(gaps, &{&1.skill_id, &1})

    prerequisites =
      Map.new(items, fn {id, _item} ->
        {id, graph |> Graph.prerequisites(id) |> Enum.filter(&Map.has_key?(items, &1))}
      end)

    unlocks =
      prerequisites
      |> Map.values()
      |> List.flatten()
      |> Enum.frequencies()

    dependencies =
      for {id, item} <- items,
          level <- (item.current_level + 1)..item.target_level//1,
          into: %{} do
        {{id, level}, step_dependencies(items, prerequisites, item, level)}
      end

    focus_rank = focus_rank(dependencies, focus)

    priority = fn {id, level} = node ->
      item = Map.fetch!(items, id)

      {Map.get(focus_rank, node, length(focus)), level, -Map.get(unlocks, id, 0), item.minutes,
       item.skill_name}
    end

    dependencies
    |> topological_order(priority, [])
    |> Enum.map(fn {id, level} -> step(graph, Map.fetch!(items, id), level) end)
  end

  # For each focused skill in turn, its steps and everything they depend on get that
  # skill's rank; unfocused steps rank after all of them.
  defp focus_rank(dependencies, focus) do
    focus
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {skill_id, rank}, ranks ->
      roots = for {{^skill_id, _level} = node, _deps} <- dependencies, do: node

      roots
      |> closure(dependencies, MapSet.new())
      |> Enum.reduce(ranks, &Map.put_new(&2, &1, rank))
    end)
  end

  defp closure([], _dependencies, seen), do: seen

  defp closure([node | rest], dependencies, seen) do
    if MapSet.member?(seen, node) do
      closure(rest, dependencies, seen)
    else
      deps = dependencies |> Map.get(node, MapSet.new()) |> MapSet.to_list()
      closure(deps ++ rest, dependencies, MapSet.put(seen, node))
    end
  end

  defp step_dependencies(items, prerequisites, item, level) do
    own = if level - 1 > item.current_level, do: [{item.skill_id, level - 1}], else: []

    needed = level |> Kernel.-(1) |> max(1) |> min(3)

    from_prerequisites =
      for prerequisite_id <- Map.fetch!(prerequisites, item.skill_id),
          prerequisite = Map.fetch!(items, prerequisite_id),
          prerequisite_level = min(needed, prerequisite.target_level),
          prerequisite_level > prerequisite.current_level do
        {prerequisite_id, prerequisite_level}
      end

    MapSet.new(own ++ from_prerequisites)
  end

  @doc "Orders nodes so each comes after its dependencies; `priority` breaks ties."
  @spec topological_order(%{id => MapSet.t(id)}, (id -> term()), [id]) :: [id] when id: term()
  def topological_order(remaining, _priority, acc) when map_size(remaining) == 0,
    do: Enum.reverse(acc)

  def topological_order(remaining, priority, acc) do
    ready = for {id, deps} <- remaining, Enum.empty?(deps), do: id

    # The catalog is tested to be acyclic; if a cycle ever slips in, break it instead
    # of failing to produce a path.
    next = Enum.min_by(if(ready == [], do: Map.keys(remaining), else: ready), priority)

    remaining
    |> Map.delete(next)
    |> Map.new(fn {id, deps} -> {id, MapSet.delete(deps, next)} end)
    |> topological_order(priority, [next | acc])
  end

  defp step(graph, %Item{} = item, level) do
    text = StepText.default(item.skill_name, level)

    %{
      skill_id: item.skill_id,
      skill_name: item.skill_name,
      level: level,
      estimated_minutes: Gaps.level_minutes(graph, item.skill_id, level, item.transfer),
      title: text.title,
      body: text.body,
      exercise: text.exercise,
      transfer_note:
        if(level == item.current_level + 1, do: StepText.transfer_note(item.transfer))
    }
  end
end
