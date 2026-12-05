defmodule Waypoint.Agent.GoalInterpreterTest do
  use Waypoint.DataCase

  @moduletag :capture_log

  import Mox
  import Waypoint.ProfilesFixtures

  alias Waypoint.Agent.{GoalInterpreter, GoalMatcher, Outcome}
  alias Waypoint.LLM.{Error, Mock}
  alias Waypoint.Skills

  setup :verify_on_exit!

  setup do
    profile =
      profile_fixture(
        %{
          goal_kind: "stack",
          goal_text: "Build a realtime chat service in Elixir with PostgreSQL"
        },
        [{"Python", 4}]
      )

    %{profile: profile}
  end

  test "uses the model's requirements and creates skills the graph lacks", %{profile: profile} do
    expect(Mock, :structured, fn %{prompt: prompt} ->
      assert prompt =~ "Python (proficient)"
      assert prompt =~ "realtime chat service"

      {:ok,
       %{
         data: %{
           "summary" => "A realtime Elixir backend",
           "requirements" => [
             %{"skill" => "Elixir", "level" => 3, "why" => "The language"},
             %{"skill" => "postgres", "level" => 3, "why" => "Storage"},
             %{"skill" => "Elixir", "level" => 2, "why" => "duplicate"}
           ]
         },
         model: "m",
         input_tokens: 1,
         output_tokens: 1
       }}
    end)

    assert %Outcome{source: :agent, result: result} = outcome = GoalInterpreter.interpret(profile)
    assert Enum.map(result.requirements, & &1.name) == ["Elixir", "postgres"]

    {:ok, profile} = GoalInterpreter.save(profile, outcome)
    by_name = Map.new(profile.requirements, &{&1.skill.name, &1})

    assert %{source: "agent", target_level: 3, rationale: "The language"} = by_name["Elixir"]
    assert by_name["Elixir"].skill.custom
    assert %{source: "agent"} = by_name["PostgreSQL"]
  end

  test "a fallback never replaces an earlier AI interpretation", %{profile: profile} do
    agent =
      Outcome.agent(%{summary: "AI", requirements: [%{name: "Elixir", level: 3, why: "AI says"}]})

    {:ok, profile} = GoalInterpreter.save(profile, agent)

    fallback =
      Outcome.fallback(
        GoalMatcher.match(profile.goal_text, Skills.graph()),
        Error.new(:timeout, "hang")
      )

    assert {:kept, kept} = GoalInterpreter.save(profile, fallback)
    assert Enum.map(kept.requirements, &{&1.skill.name, &1.source}) == [{"Elixir", "agent"}]
    assert GoalInterpreter.kept(fallback).result.summary =~ "Kept your earlier AI interpretation"
  end

  test "falls back to offline matching when the model fails", %{profile: profile} do
    expect(Mock, :structured, fn _ -> {:error, Error.new(:overloaded, "HTTP 529")} end)

    assert %Outcome{source: :fallback, error: %Error{kind: :overloaded}} =
             outcome = GoalInterpreter.interpret(profile)

    {:ok, profile} = GoalInterpreter.save(profile, outcome)
    names = Enum.map(profile.requirements, & &1.skill.name)

    assert "PostgreSQL" in names
    assert Enum.all?(profile.requirements, &(&1.source == "template"))
  end

  test "rejects answers with invalid levels" do
    data = %{"summary" => "x", "requirements" => [%{"skill" => "Go", "level" => 9, "why" => "y"}]}
    assert {:error, "invalid requirement" <> _} = GoalInterpreter.validate(data)
  end

  describe "GoalMatcher" do
    test "matches templates by keyword and skills by name" do
      result =
        GoalMatcher.match(
          "I want to become a DevOps engineer, mostly k8s and Terraform",
          Skills.graph()
        )

      names = Enum.map(result.requirements, & &1.name)
      assert result.summary =~ "DevOps engineer"
      assert "Terraform" in names
      assert "Kubernetes" in names
    end

    test "an Elixir goal matches the Elixir template, not another backend" do
      result =
        GoalMatcher.match(
          "Move to backend development in Elixir with Phoenix and PostgreSQL",
          Skills.graph()
        )

      assert result.summary =~ "Elixir / Phoenix"
      assert "Phoenix" in Enum.map(result.requirements, & &1.name)
    end

    test "does not mistake ordinary words for short aliases" do
      result = GoalMatcher.match("I want to go deeper into SQL", Skills.graph())

      assert Enum.map(result.requirements, & &1.name) == ["SQL"]
    end
  end
end
