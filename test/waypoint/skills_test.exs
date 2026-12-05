defmodule Waypoint.SkillsTest do
  use Waypoint.DataCase

  alias Waypoint.Skills
  alias Waypoint.Skills.{Catalog, Graph}

  describe "catalog" do
    test "every skill name it mentions exists in the Proxify graph" do
      graph = Skills.graph()

      unknown =
        Enum.reject(Catalog.referenced_names(), &match?({:ok, _}, Graph.lookup(graph, &1)))

      assert unknown == []
    end

    test "extra skills are seeded as custom skills, not passed off as graph skills" do
      graph = Skills.graph()

      for name <- Catalog.extra_skills() do
        assert {:ok, id} = Graph.lookup(graph, name)
        assert Graph.skill!(graph, id).custom
      end
    end

    test "mentioned/2 finds skills by name or alias, in order of appearance" do
      graph = Skills.graph()
      names = &Enum.map(Graph.mentioned(graph, &1), fn id -> Graph.name(graph, id) end)

      assert names.("I'd rather start with Elixir, then postgres and Docker") ==
               ["Elixir", "PostgreSQL", "Docker"]

      assert names.("it is good to go") == []
      assert names.(nil) == []
    end

    test "prerequisites contain no cycles" do
      prerequisites = Catalog.prerequisite_map()

      for skill <- Map.keys(prerequisites) do
        refute reaches?(prerequisites, skill, skill, MapSet.new()),
               "#{skill} is its own prerequisite"
      end
    end

    test "goal templates have unique slugs and levels between 1 and 5" do
      slugs = Enum.map(Catalog.goals(), & &1.slug)
      assert slugs == Enum.uniq(slugs)

      for goal <- Catalog.goals(), {_name, level} <- goal.requirements do
        assert level in 1..5
      end
    end
  end

  describe "graph lookup" do
    test "is case-insensitive and understands aliases" do
      graph = Skills.graph()

      assert {:ok, id} = Graph.lookup(graph, "PostgreSQL")
      assert {:ok, ^id} = Graph.lookup(graph, "  postgresql ")
      assert {:ok, ^id} = Graph.lookup(graph, "postgres")
      assert {:ok, _} = Graph.lookup(graph, "k8s")
      assert :error = Graph.lookup(graph, "Haskell")
    end
  end

  describe "transfer" do
    setup do
      graph = Skills.graph()
      id = fn name -> elem(Graph.lookup(graph, name), 1) end
      %{graph: graph, id: id}
    end

    test "a sibling in the same family discounts effort", %{graph: graph, id: id} do
      assert %{discount: 0.3, from: "MySQL"} =
               Graph.transfer(graph, id.("PostgreSQL"), %{id.("MySQL") => 4})
    end

    test "knowing a child means you already use the parent", %{graph: graph, id: id} do
      assert %{discount: 0.4, from: "React.js"} =
               Graph.transfer(graph, id.("JavaScript"), %{id.("React.js") => 3})
    end

    test "the strongest relation wins", %{graph: graph, id: id} do
      known = %{id.("Python") => 4, id.("Django") => 3}

      assert %{discount: 0.3, from: "Django"} = Graph.transfer(graph, id.("FastAPI"), known)
    end

    test "beginner-level knowledge does not transfer", %{graph: graph, id: id} do
      assert Graph.transfer(graph, id.("PostgreSQL"), %{id.("MySQL") => 2}) == nil
    end
  end

  describe "find_or_create_skill/1" do
    test "returns graph skills by alias" do
      assert {:ok, %{name: "Kubernetes", custom: false}} = Skills.find_or_create_skill("K8s")
    end

    test "creates skills that are not in the graph as custom" do
      assert {:ok, %{name: "Haskell", custom: true} = haskell} =
               Skills.find_or_create_skill(" Haskell ")

      assert {:ok, ^haskell} = Skills.find_or_create_skill("haskell")
    end
  end

  defp reaches?(prerequisites, from, target, seen) do
    prerequisites
    |> Map.get(from, [])
    |> Enum.any?(fn next ->
      next == target or
        (not MapSet.member?(seen, next) and
           reaches?(prerequisites, next, target, MapSet.put(seen, from)))
    end)
  end
end
