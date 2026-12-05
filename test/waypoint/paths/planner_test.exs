defmodule Waypoint.Paths.PlannerTest do
  use Waypoint.DataCase

  alias Waypoint.{Gaps, Skills}
  alias Waypoint.Paths.Planner
  alias Waypoint.Skills.Graph

  setup do
    graph = Skills.graph()
    %{graph: graph, id: fn name -> elem(Graph.lookup(graph, name), 1) end}
  end

  defp plan(graph, known, requirements) do
    analysis =
      Gaps.analyze(
        graph,
        known,
        Enum.map(requirements, fn {id, level} ->
          %{skill_id: id, target_level: level, source: "template"}
        end)
      )

    Planner.plan(graph, analysis)
  end

  test "every skill comes after its prerequisites", %{graph: graph, id: id} do
    steps = plan(graph, %{}, [{id.("Next.js"), 3}, {id.("Kubernetes"), 3}])
    order = steps |> Enum.map(& &1.skill_name) |> Enum.uniq()

    for {skill, prerequisite} <- [
          {"Next.js", "React.js"},
          {"React.js", "JavaScript"},
          {"Kubernetes", "Docker"},
          {"Docker", "Linux"}
        ] do
      assert index(order, prerequisite) < index(order, skill),
             "#{prerequisite} should come before #{skill} in #{inspect(order)}"
    end
  end

  test "spirals: every skill's first step comes before any skill's third level", %{
    graph: graph,
    id: id
  } do
    steps = plan(graph, %{}, [{id.("Machine Learning"), 4}, {id.("Docker"), 3}])

    last_first_step =
      steps |> Enum.with_index() |> Enum.filter(&(elem(&1, 0).level == 1)) |> List.last()

    first_third_level = Enum.find_index(steps, &(&1.level == 3))

    assert elem(last_first_step, 1) < first_third_level
    assert Enum.any?(steps, &(&1.skill_name == "Machine Learning" and &1.level == 1))
  end

  test "a step waits for its prerequisite's matching level", %{graph: graph, id: id} do
    steps = plan(graph, %{}, [{id.("Kubernetes"), 3}])

    position = fn name, level ->
      Enum.find_index(steps, &({&1.skill_name, &1.level} == {name, level}))
    end

    assert position.("Docker", 2) < position.("Kubernetes", 3)
    assert position.("Linux", 1) < position.("Docker", 1)
  end

  test "one step per level, starting above the current level", %{graph: graph, id: id} do
    steps = plan(graph, %{id.("Python") => 2}, [{id.("Python"), 4}])

    assert Enum.map(steps, & &1.level) == [3, 4]
    assert Enum.all?(steps, &(&1.title =~ "Python"))
  end

  test "the transfer note sits on the first step of a skill only", %{graph: graph, id: id} do
    known = %{id.("SQL") => 3, id.("MySQL") => 4}
    [first, second] = plan(graph, known, [{id.("PostgreSQL"), 2}])

    assert first.transfer_note =~ "MySQL"
    assert second.transfer_note == nil
  end

  test "an empty gap gives an empty path", %{graph: graph, id: id} do
    assert plan(graph, %{id.("Git") => 4}, [{id.("Git"), 3}]) == []
  end

  test "topological_order/3 breaks cycles instead of hanging" do
    deps = %{a: MapSet.new([:b]), b: MapSet.new([:a]), c: MapSet.new()}

    assert [:c | rest] = Planner.topological_order(deps, &Atom.to_string/1, [])
    assert Enum.sort(rest) == [:a, :b]
  end

  defp index(list, value), do: Enum.find_index(list, &(&1 == value))
end
