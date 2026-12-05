defmodule Waypoint.Agent.StepTailorTest do
  use Waypoint.DataCase

  @moduletag :capture_log

  import Mox
  import Waypoint.ProfilesFixtures

  alias Waypoint.Agent.{Outcome, StepTailor}
  alias Waypoint.LLM.{Error, Mock}
  alias Waypoint.Paths

  setup :verify_on_exit!

  setup do
    profile = profile_fixture(%{goal_template: "backend-python"}, [{"Python", 4}])
    {:ok, path} = Paths.rebuild_path(profile)
    %{profile: profile, path: path}
  end

  test "rewrites the next steps and ignores ids it wasn't asked about", %{
    profile: profile,
    path: path
  } do
    [first, second | _] = StepTailor.pending_steps(path, 2)

    expect(Mock, :structured, fn %{prompt: prompt} ->
      assert prompt =~ "id #{first.id}:"
      assert prompt =~ "Python (proficient)"

      steps = [
        %{
          "id" => first.id,
          "title" => "Tailored",
          "body" => "Because you know Python...",
          "exercise" => "Do X"
        },
        %{"id" => second.id, "title" => "  ", "body" => "empty title", "exercise" => "x"},
        %{"id" => -1, "title" => "Rogue", "body" => "not asked", "exercise" => "x"}
      ]

      {:ok, %{data: %{"steps" => steps}, model: "m", input_tokens: 1, output_tokens: 1}}
    end)

    assert %Outcome{source: :agent, result: 1} = StepTailor.tailor(profile, path, 2)

    path = Paths.active_path(profile)
    assert %{title: "Tailored", tailored: true} = Enum.find(path.steps, &(&1.id == first.id))
    refute Enum.find(path.steps, &(&1.id == second.id)).tailored
  end

  test "on failure the generic text stays", %{profile: profile, path: path} do
    expect(Mock, :structured, fn _ -> {:error, Error.new(:timeout, "slow")} end)

    assert %Outcome{source: :fallback, result: 0, error: %Error{kind: :timeout}} =
             StepTailor.tailor(profile, path)

    assert Paths.active_path(profile).steps |> Enum.map(& &1.title) ==
             Enum.map(path.steps, & &1.title)
  end
end
