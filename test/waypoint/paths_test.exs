defmodule Waypoint.PathsTest do
  use Waypoint.DataCase

  import Waypoint.ProfilesFixtures

  alias Waypoint.{Paths, Profiles}
  alias Waypoint.Paths.Progress

  setup do
    profile = profile_fixture(%{goal_template: "devops", weekly_minutes: 300}, [{"Git", 3}])
    {:ok, path} = Paths.rebuild_path(profile, "Goal set")
    %{profile: profile, path: path}
  end

  test "the first version describes itself", %{path: path} do
    assert %{version: 1, active: true} = path
    assert %{"first_version" => true, "reason" => "Goal set"} = path.change_summary
    assert path.steps != []
    assert path.total_minutes == Enum.sum_by(path.steps, & &1.estimated_minutes)
  end

  test "rebuilding without changes keeps the same version", %{profile: profile, path: path} do
    assert {:ok, %{id: same_id}} = Paths.rebuild_path(Profiles.reload(profile))
    assert same_id == path.id
  end

  test "completing a step raises the profile's level and moves 'next' along", %{
    profile: profile,
    path: path
  } do
    progress = Paths.progress(path, profile)
    first = progress.next_step

    {:ok, _} = Paths.complete_step(first)

    profile = Profiles.reload(profile)
    assert Profiles.known_levels(profile)[first.skill_id] == first.level

    path = Paths.active_path(profile)
    assert %Progress{done: 1, next_step: next} = Paths.progress(path, profile)
    assert next.id != first.id
  end

  test "a goal change creates a new version, keeps finished work and explains the change",
       %{profile: profile, path: path} do
    linux_step = Enum.find(path.steps, &(&1.skill.name == "Linux"))
    {:ok, _} = Paths.complete_step(linux_step)

    {:ok, profile} = Profiles.add_requirement(Profiles.reload(profile), "Golang", 2)
    {:ok, new_path} = Paths.rebuild_path(profile, "Added Golang")

    assert new_path.version == 2
    refute Paths.get_step!(linux_step.id).learning_path.active

    assert [%{status: "done", skill_id: linux_id} | _] = new_path.steps
    assert linux_id == linux_step.skill_id

    summary = new_path.change_summary
    assert summary["reason"] == "Added Golang"
    assert summary["kept_done"] == 1
    assert "Golang → level 1" in summary["added"]
    assert summary["minutes_after"] > 0
  end

  test "a focus reorders the path and the summary says what moved up", %{profile: profile} do
    {:ok, kubernetes} = Waypoint.Skills.Graph.lookup(Waypoint.Skills.graph(), "Kubernetes")
    {:ok, profile} = Profiles.focus(profile, kubernetes)
    {:ok, path} = Paths.rebuild_path(profile, "Kubernetes first")

    assert %{"added" => [], "removed" => [], "moved_up" => moved_up} = path.change_summary
    assert "Kubernetes" in moved_up
  end

  test "dropping a requirement removes its steps from the next version", %{profile: profile} do
    kubernetes = Enum.find(profile.requirements, &(&1.skill.name == "Kubernetes"))
    {:ok, profile} = Profiles.remove_requirement(profile, kubernetes.id)
    {:ok, path} = Paths.rebuild_path(profile, "Removed Kubernetes")

    refute Enum.any?(path.steps, &(&1.skill.name == "Kubernetes"))
    assert Enum.any?(path.change_summary["removed"], &(&1 =~ "Kubernetes"))
  end

  test "tailored text survives a rebuild for the same step", %{profile: profile, path: path} do
    step = List.last(path.steps)

    assert 1 =
             Paths.apply_tailoring(path, %{
               step.id => %{title: "Custom", body: "Just for you", exercise: "Do it"}
             })

    {:ok, profile} = Profiles.add_requirement(Profiles.reload(profile), "Golang", 1)
    {:ok, new_path} = Paths.rebuild_path(profile)

    same = Enum.find(new_path.steps, &({&1.skill_id, &1.level} == {step.skill_id, step.level}))
    assert %{title: "Custom", tailored: true} = same
  end

  test "progress gives an ETA from the weekly budget" do
    path = %Waypoint.Paths.LearningPath{
      steps: [
        %Waypoint.Paths.Step{status: "done", estimated_minutes: 100},
        %Waypoint.Paths.Step{status: "todo", estimated_minutes: 600}
      ]
    }

    progress = Progress.compute(path, 300, ~D[2026-12-05])

    assert %Progress{done: 1, total: 2, percent: 50, remaining_minutes: 600} = progress
    assert progress.eta == ~D[2026-12-19]
  end
end
