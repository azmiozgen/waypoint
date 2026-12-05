defmodule Waypoint.AgentTest do
  use Waypoint.DataCase

  @moduletag :capture_log

  import Mox
  import Waypoint.ProfilesFixtures

  alias Waypoint.Agent
  alias Waypoint.LLM.{Error, Faults, Mock}

  setup :verify_on_exit!

  setup do
    on_exit(fn -> Faults.set(:none) end)
    profile = profile_fixture()
    Phoenix.PubSub.subscribe(Waypoint.PubSub, Agent.topic(profile.id))
    %{profile: profile}
  end

  @request %{system: "s", prompt: "p", schema: %{}}

  defp ok(data), do: {:ok, %{data: data, model: "m", input_tokens: 1, output_tokens: 2}}
  defp validate(%{"n" => n}) when is_integer(n), do: {:ok, n}
  defp validate(_), do: {:error, "no n"}

  test "returns validated data and records the run", %{profile: profile} do
    expect(Mock, :structured, fn @request -> ok(%{"n" => 7}) end)

    assert {:ok, 7} = Agent.call("test", profile.id, @request, &validate/1)
    assert_receive {:agent_run, %{status: "ok", purpose: "test", model: "m", output_tokens: 2}}
    assert [%{status: "ok"}] = Agent.recent_runs(profile.id)
  end

  test "passes LLM errors through and records a fallback", %{profile: profile} do
    expect(Mock, :structured, fn _ -> {:error, Error.new(:rate_limited, "HTTP 429")} end)

    assert {:error, %Error{kind: :rate_limited}} =
             Agent.call("test", profile.id, @request, &validate/1)

    assert_receive {:agent_run, %{status: "fallback", error: "rate_limited: HTTP 429"}}
  end

  test "data that fails validation is invalid output", %{profile: profile} do
    expect(Mock, :structured, fn _ -> ok(%{"something" => "else"}) end)

    assert {:error, %Error{kind: :invalid_output, message: "no n"}} =
             Agent.call("test", profile.id, @request, &validate/1)
  end

  test "a call that hangs is cut off at the deadline", %{profile: profile} do
    expect(Mock, :structured, fn _ -> Process.sleep(:infinity) end)

    {elapsed_us, result} =
      :timer.tc(fn -> Agent.call("test", profile.id, @request, &validate/1) end)

    assert {:error, %Error{kind: :timeout}} = result
    assert elapsed_us < 2_000_000
  end

  test "a call that crashes does not take the caller down", %{profile: profile} do
    expect(Mock, :structured, fn _ -> raise "boom" end)

    assert {:error, %Error{kind: :crashed}} =
             Agent.call("test", profile.id, @request, &validate/1)
  end

  test "simulated outages short-circuit the adapter", %{profile: profile} do
    Faults.set(:server_error)

    assert {:error, %Error{kind: :overloaded}} =
             Agent.call("test", profile.id, @request, &validate/1)

    Faults.set(:malformed)

    assert {:error, %Error{kind: :invalid_output}} =
             Agent.call("test", profile.id, @request, &validate/1)

    Faults.set(:timeout)

    assert {:error, %Error{kind: :timeout}} =
             Agent.call("test", profile.id, @request, &validate/1)
  end
end
