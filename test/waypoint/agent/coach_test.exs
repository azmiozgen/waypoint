defmodule Waypoint.Agent.CoachTest do
  use Waypoint.DataCase

  @moduletag :capture_log

  import Mox
  import Waypoint.ProfilesFixtures

  alias Waypoint.Agent.Coach
  alias Waypoint.Agent.Coach.{Change, Offline}
  alias Waypoint.LLM.{Error, Mock}
  alias Waypoint.{Paths, Profiles, Skills}
  alias Waypoint.Skills.Graph

  setup :verify_on_exit!

  setup do
    profile = profile_fixture(%{goal_template: "backend-elixir"}, [{"Python", 4}])
    {:ok, path} = Paths.rebuild_path(profile)
    %{profile: profile, path: path, graph: Skills.graph()}
  end

  defp answer(reply, changes) do
    changes =
      for {action, skill, level} <- changes,
          do: %{"action" => action, "skill" => skill, "level" => level}

    {:ok,
     %{
       data: %{"reply" => reply, "changes" => changes},
       model: "m",
       input_tokens: 1,
       output_tokens: 1
     }}
  end

  describe "ask/4 with the model" do
    test "sends the path and the conversation, and parses proposals", %{
      profile: profile,
      path: path
    } do
      expect(Mock, :structured, fn %{prompt: prompt} ->
        assert prompt =~ "Python 4"
        assert prompt =~ "1. "
        assert prompt =~ "Developer: Why HTML?\nCoach: Phoenix renders it."
        assert prompt =~ "Developer: Start with Elixir"

        answer("Fine: Elixir has no prerequisites, so it can go first.", [
          {"focus", "elixir", 0},
          {"set_skill_level", "Docker", 2},
          {"teleport", "Docker", 1},
          {"set_target", "Nonexistent Skill", 3},
          {"focus", "Elixir", 0}
        ])
      end)

      history = [%{role: :user, text: "Why HTML?"}, %{role: :coach, text: "Phoenix renders it."}]
      outcome = Coach.ask(profile, path, "Start with Elixir", history)

      assert outcome.source == :agent
      assert outcome.result.reply =~ "Elixir has no prerequisites"

      assert [
               %Change{action: "focus", skill_name: "Elixir"},
               %Change{action: "set_skill_level", level: 2}
             ] =
               outcome.result.changes
    end

    test "a question gets an answer and no changes", %{profile: profile, path: path} do
      expect(Mock, :structured, fn _ -> answer("Because Phoenix renders HTML.", []) end)

      assert %{source: :agent, result: %{changes: []}} = Coach.ask(profile, path, "Why HTML?")
    end

    test "falls back to the offline reader when the call fails", %{profile: profile, path: path} do
      expect(Mock, :structured, fn _ -> {:error, Error.new(:overloaded, "529")} end)

      outcome = Coach.ask(profile, path, "Start with Phoenix")

      assert outcome.source == :fallback
      assert outcome.error.kind == :overloaded
      assert [%Change{action: "focus", skill_name: "Phoenix"}] = outcome.result.changes
    end

    test "an empty reply counts as a failure", %{profile: profile, path: path} do
      expect(Mock, :structured, fn _ -> answer("  ", [{"focus", "Elixir", 0}]) end)

      assert %{source: :fallback, error: %Error{kind: :invalid_output}} =
               Coach.ask(profile, path, "Start with Elixir")
    end
  end

  describe "the offline reader" do
    for {message, expected} <- [
          {"Can I start with Elixir?", [{"focus", "Elixir", 0}]},
          {"I already know Docker basics", [{"set_skill_level", "Docker", 2}]},
          {"I've used Linux in production for years", [{"set_skill_level", "Linux", 4}]},
          {"Skip JavaScript please", [{"remove_from_goal", "JavaScript", 0}]},
          {"Elixir before HTML", [{"focus", "Elixir", 0}]},
          {"Please add Kubernetes", [{"add_to_goal", "Kubernetes", 3}]},
          {"Stop focusing on Elixir", [{"unfocus", "Elixir", 0}]}
        ] do
      test "reads #{inspect(message)}", %{graph: graph} do
        %{changes: changes, reply: reply} = Offline.propose(unquote(message), graph)

        assert Enum.map(changes, &{&1.action, &1.skill_name, &1.level}) ==
                 unquote(Macro.escape(expected))

        assert reply =~ "Matched offline"
      end
    end

    test "says so when it understands nothing", %{graph: graph} do
      assert %{changes: [], reply: "I couldn't" <> _} =
               Offline.propose("Why is it so long?", graph)

      assert %{changes: []} = Offline.propose("Start with something fun", graph)
    end
  end

  describe "applying changes" do
    test "focus moves a skill's steps to the front of the rebuilt path", %{
      profile: profile,
      graph: graph
    } do
      {:ok, docker} = Graph.lookup(graph, "Docker")
      {:ok, change} = Change.new("focus", docker, "Docker", 0)

      {:ok, profile} = Change.apply_to(change, profile)
      {:ok, path} = Paths.rebuild_path(profile, "Coach: put Docker first")

      assert profile.focus_skill_ids == [docker]

      first_non_focus = Enum.find_index(path.steps, &(&1.skill.name not in ["Docker", "Linux"]))
      assert path.steps |> Enum.take(first_non_focus) |> Enum.any?(&(&1.skill.name == "Docker"))
    end

    test "dropping a skill that is only a prerequisite excludes it", %{
      profile: profile,
      graph: graph
    } do
      {:ok, html} = Graph.lookup(graph, "HTML")
      {:ok, change} = Change.new("remove_from_goal", html, "HTML", 0)

      {:ok, profile} = Change.apply_to(change, profile)
      {:ok, path} = Paths.rebuild_path(profile)

      refute Enum.any?(path.steps, &(&1.skill.name == "HTML"))
    end

    test "knowing a skill raises the profile's level", %{profile: profile, graph: graph} do
      {:ok, docker} = Graph.lookup(graph, "Docker")
      {:ok, change} = Change.new("set_skill_level", docker, "Docker", 2)

      {:ok, profile} = Change.apply_to(change, profile)
      assert Profiles.known_levels(profile)[docker] == 2
    end

    test "every proposal has a readable label" do
      for action <- Change.actions() do
        {:ok, change} = Change.new(action, 1, "Docker", 2)
        assert Change.describe(change) =~ "Docker"
      end
    end
  end
end
