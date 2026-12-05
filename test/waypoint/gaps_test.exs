defmodule Waypoint.GapsTest do
  use Waypoint.DataCase

  import Waypoint.ProfilesFixtures

  alias Waypoint.{Gaps, Profiles, Skills}
  alias Waypoint.Skills.Graph

  setup do
    graph = Skills.graph()
    %{graph: graph, id: fn name -> elem(Graph.lookup(graph, name), 1) end}
  end

  defp requirement(id, level, source \\ "template"),
    do: %{skill_id: id, target_level: level, source: source}

  test "pulls in prerequisites one level below the skill that needs them", %{
    graph: graph,
    id: id
  } do
    analysis = Gaps.analyze(graph, %{}, [requirement(id.("Kubernetes"), 3)])

    by_name = Map.new(analysis.gaps, &{&1.skill_name, &1})
    assert %{target_level: 3, source: "template"} = by_name["Kubernetes"]
    assert %{target_level: 2, source: "prerequisite", required_by: deps} = by_name["Docker"]
    assert "Kubernetes" in deps
    # Linux is needed by Kubernetes (at 2) and by Docker (at 1): the higher level wins.
    assert %{target_level: 2} = by_name["Linux"]
  end

  test "an explicit requirement keeps its source and level when also a prerequisite", %{
    graph: graph,
    id: id
  } do
    analysis =
      Gaps.analyze(graph, %{}, [requirement(id.("Kubernetes"), 3), requirement(id.("Docker"), 4)])

    docker = Enum.find(analysis.gaps, &(&1.skill_name == "Docker"))
    assert %{target_level: 4, source: "template", required_by: ["Kubernetes"]} = docker
  end

  test "skills the developer already has are covered, not gaps", %{graph: graph, id: id} do
    known = %{id.("Docker") => 4, id.("Linux") => 3}
    analysis = Gaps.analyze(graph, known, [requirement(id.("Kubernetes"), 3)])

    assert Enum.map(analysis.gaps, & &1.skill_name) == ["Kubernetes"]
    assert Enum.map(analysis.covered, & &1.skill_name) |> Enum.sort() == ["Docker", "Linux"]
    assert analysis.total_minutes == hd(analysis.gaps).minutes
  end

  test "excluded skills are not pulled in as prerequisites", %{graph: graph, id: id} do
    analysis =
      Gaps.analyze(graph, %{}, [requirement(id.("Kubernetes"), 3)], MapSet.new([id.("Linux")]))

    refute "Linux" in Enum.map(analysis.gaps, & &1.skill_name)
  end

  test "transfer from a related skill makes a gap cheaper", %{graph: graph, id: id} do
    postgres = [requirement(id.("PostgreSQL"), 3)]

    [cold] = Gaps.analyze(graph, %{id.("SQL") => 3}, postgres).gaps
    [warm] = Gaps.analyze(graph, %{id.("SQL") => 3, id.("MySQL") => 4}, postgres).gaps

    assert %{from: "MySQL", discount: 0.3} = warm.transfer
    assert warm.minutes < cold.minutes
  end

  test "for_profile/1 respects requirements the user removed" do
    profile = profile_fixture(%{goal_template: "devops"}, [{"Linux", 2}])
    docker = Enum.find(profile.requirements, &(&1.skill.name == "Docker"))
    {:ok, profile} = Profiles.remove_requirement(profile, docker.id)

    names = Enum.map(Gaps.for_profile(profile).gaps, & &1.skill_name)

    refute "Docker" in names
    assert "Kubernetes" in names
  end

  test "an excluded prerequisite stays out until restored" do
    profile = profile_fixture(%{goal_template: "devops"})
    linux = Enum.find(Gaps.for_profile(profile).gaps, &(&1.skill_name == "Linux"))

    {:ok, profile} = Profiles.exclude_skill(profile, linux.skill_id)
    refute "Linux" in Enum.map(Gaps.for_profile(profile).gaps, & &1.skill_name)

    exclusion = Enum.find(profile.requirements, &(&1.skill_id == linux.skill_id))
    {:ok, profile} = Profiles.restore_requirement(profile, exclusion.id)
    assert "Linux" in Enum.map(Gaps.for_profile(profile).gaps, & &1.skill_name)
  end
end
