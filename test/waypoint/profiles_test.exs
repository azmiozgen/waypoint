defmodule Waypoint.ProfilesTest do
  use Waypoint.DataCase, async: true

  import Waypoint.ProfilesFixtures

  alias Waypoint.Profiles

  describe "profiles" do
    test "create_profile/1 validates the basics" do
      assert {:error, changeset} = Profiles.create_profile(%{name: "", weekly_minutes: 5})
      assert %{name: ["can't be blank"], weekly_minutes: [_]} = errors_on(changeset)

      assert {:error, changeset} =
               Profiles.create_profile(%{name: "Ada", goal_template: "astronaut"})

      assert %{goal_template: ["is not a known goal"]} = errors_on(changeset)
    end

    test "choosing a goal template fills in its requirements" do
      profile = profile_fixture(%{goal_template: "ml-engineer"})

      names = Enum.map(profile.requirements, & &1.skill.name)
      assert "Machine Learning" in names
      assert Enum.all?(profile.requirements, &(&1.source == "template"))
    end

    test "switching template replaces template requirements but keeps hand-added ones" do
      profile = profile_fixture(%{goal_template: "ml-engineer"})
      {:ok, profile} = Profiles.add_requirement(profile, "Elixir", 3)
      {:ok, profile} = Profiles.update_profile(profile, %{goal_template: "devops"})

      names = Enum.map(profile.requirements, & &1.skill.name)
      assert "Kubernetes" in names
      assert "Elixir" in names
      refute "Machine Learning" in names
    end
  end

  describe "skills" do
    test "put_skill/3 adds graph and custom skills and updates levels" do
      profile = profile_fixture(%{}, [{"python", 4}, {"Elixir", 1}])
      {:ok, profile} = Profiles.put_skill(profile, "Elixir", 2)

      levels = Map.new(profile.skills, &{&1.skill.name, &1.level})
      assert levels == %{"Python" => 4, "Elixir" => 2}
    end

    test "raise_skill_level/3 never lowers a level" do
      profile = profile_fixture(%{}, [{"Python", 4}])
      [%{skill_id: python}] = profile.skills

      {:ok, profile} = Profiles.raise_skill_level(profile, python, 2)
      assert [%{level: 4}] = profile.skills

      {:ok, profile} = Profiles.raise_skill_level(profile, python, 5)
      assert [%{level: 5}] = profile.skills
    end
  end

  describe "requirements" do
    test "removing a template requirement marks it removed and can be undone" do
      profile = profile_fixture(%{goal_template: "devops"})
      kubernetes = Enum.find(profile.requirements, &(&1.skill.name == "Kubernetes"))

      {:ok, profile} = Profiles.remove_requirement(profile, kubernetes.id)
      refute kubernetes.skill_id in Enum.map(Profiles.active_requirements(profile), & &1.skill_id)

      {:ok, profile} = Profiles.restore_requirement(profile, kubernetes.id)
      assert kubernetes.skill_id in Enum.map(Profiles.active_requirements(profile), & &1.skill_id)
    end

    test "removing a hand-added requirement deletes it" do
      {:ok, profile} = Profiles.add_requirement(profile_fixture(), "Rust", 2)
      [requirement] = profile.requirements

      {:ok, profile} = Profiles.remove_requirement(profile, requirement.id)
      assert profile.requirements == []
    end
  end
end
