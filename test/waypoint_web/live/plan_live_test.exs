defmodule WaypointWeb.PlanLiveTest do
  use WaypointWeb.ConnCase

  @moduletag :capture_log

  import Mox
  import Phoenix.LiveViewTest
  import Waypoint.ProfilesFixtures

  alias Waypoint.{Demo, Paths}
  alias Waypoint.LLM.{Error, Faults, Mock}

  setup :verify_on_exit!

  setup do
    on_exit(fn -> Faults.set(:none) end)
    # Unless a test says otherwise, the LLM is down: every page must work without it.
    stub(Mock, :structured, fn _ -> {:error, Error.new(:overloaded, "HTTP 529")} end)
    :ok
  end

  defp llm_answer(data), do: {:ok, %{data: data, model: "m", input_tokens: 1, output_tokens: 1}}

  test "shows the gap, the path and the next step", %{conn: conn} do
    profile = profile_fixture(%{goal_template: "devops"}, [{"Git", 3}])
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)

    assert has_element?(view, "#gaps li", "Kubernetes")
    assert has_element?(view, "#covered", "Git")
    assert has_element?(view, "#next-step")
    assert has_element?(view, "#steps li")
  end

  test "completing the next step moves progress along", %{conn: conn} do
    profile = profile_fixture(%{goal_template: "devops"})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)
    first = Paths.active_path(profile) |> Paths.progress(profile) |> Map.fetch!(:next_step)

    view |> element("#complete-next") |> render_click()

    assert has_element?(view, "#progress", "1 of")
    refute has_element?(view, "#next-step", first.title)
    assert has_element?(view, "#profile-skill-#{first.skill_id}")
  end

  test "adding a skill to the goal rebuilds the path and explains the change", %{conn: conn} do
    profile = profile_fixture(%{goal_template: "devops"})
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)

    view
    |> form("#requirement-form", requirement: %{name: "Golang", level: "2"})
    |> render_submit()

    assert has_element?(view, "#change-summary", "you added Golang")
    assert has_element?(view, "#gaps li", "Golang")
  end

  test "the agent interprets a free-text goal on first visit", %{conn: conn} do
    expect(Mock, :structured, fn %{prompt: prompt} ->
      assert prompt =~ "Elixir"

      llm_answer(%{
        "summary" => "Backend work in Elixir",
        "requirements" => [
          %{"skill" => "Elixir", "level" => 3, "why" => "Your new main language"},
          %{"skill" => "PostgreSQL", "level" => 3, "why" => "The database you named"}
        ]
      })
    end)

    profile = Demo.create_profile!()
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)

    assert has_element?(view, "#goal-outcome", "Backend work in Elixir")
    assert has_element?(view, "#gaps li", "Elixir")
    assert has_element?(view, "#agent-runs li", "Interpret goal")
  end

  test "when the agent fails, the goal is matched offline and the page says why", %{conn: conn} do
    profile = Demo.create_profile!()
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)

    assert has_element?(view, "#goal-outcome", "AI unavailable (the API is overloaded)")
    assert has_element?(view, "#goal-outcome-retry")
    assert has_element?(view, "#gaps li", "PostgreSQL")
    assert has_element?(view, "#next-step")
  end

  test "a simulated outage is visible and tailoring falls back", %{conn: conn} do
    profile = profile_fixture(%{goal_template: "backend-python"}, [{"Python", 4}])
    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)

    view |> form("#fault-form", fault: "malformed") |> render_change()
    assert has_element?(view, "#agent-status", "Simulated outage")

    view |> element("#tailor-steps") |> render_click()
    render_async(view)

    assert has_element?(view, "#tailor-outcome", "Steps keep their standard text")
    assert has_element?(view, "#agent-runs li", "invalid_output")
  end

  test "tailored steps show the agent's text", %{conn: conn} do
    profile = profile_fixture(%{goal_template: "backend-python"}, [{"Python", 4}])
    {:ok, path} = Paths.rebuild_path(profile)
    [next | _] = path.steps

    expect(Mock, :structured, fn _ ->
      llm_answer(%{
        "steps" => [
          %{
            "id" => next.id,
            "title" => "Routes like Flask, types like dataclasses",
            "body" => "b",
            "exercise" => "e"
          }
        ]
      })
    end)

    {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
    render_async(view)

    assert has_element?(view, "#next-step", "Routes like Flask, types like dataclasses")
  end

  describe "target date" do
    test "the first plan's estimate becomes the target", %{conn: conn} do
      profile = profile_fixture(%{goal_template: "devops"})
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      render_async(view)

      assert Waypoint.Profiles.get_profile!(profile.id).target_finish_on
      assert has_element?(view, "#pace", "On track")
    end

    test "late: keeping the date raises the weekly time", %{conn: conn} do
      profile = late_profile()
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      render_async(view)

      assert has_element?(view, "#pace", "past your target")

      view |> element("#keep-date") |> render_click()

      assert Waypoint.Profiles.get_profile!(profile.id).weekly_minutes > 300
      assert has_element?(view, "#pace", "On track")
    end

    test "late: moving the date accepts the new estimate", %{conn: conn} do
      profile = late_profile()
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      render_async(view)

      view |> element("#move-date") |> render_click()

      assert has_element?(view, "#pace", "On track")
      assert Waypoint.Profiles.get_profile!(profile.id).weekly_minutes == 300
    end
  end

  defp late_profile do
    profile_fixture(%{goal_template: "devops", target_finish_on: Date.add(Date.utc_today(), 60)})
  end

  describe "coach" do
    setup %{conn: conn} do
      profile = profile_fixture(%{goal_template: "backend-elixir"}, [{"Python", 4}])
      {:ok, view, _html} = live(conn, ~p"/profiles/#{profile}")
      render_async(view)
      %{view: view, profile: profile}
    end

    test "answers, proposes a change, and applying it rebuilds the path", %{view: view} do
      expect(Mock, :structured, fn %{prompt: prompt} ->
        assert prompt =~ "Developer: Can I do Docker first?"

        llm_answer(%{
          "reply" => "Yes. Docker needs Linux basics, so those come along.",
          "changes" => [%{"action" => "focus", "skill" => "Docker", "level" => 0}]
        })
      end)

      view |> form("#coach-form", coach: %{message: "Can I do Docker first?"}) |> render_submit()
      render_async(view)

      assert has_element?(view, "#coach-messages", "Can I do Docker first?")
      assert has_element?(view, "#coach-messages", "Linux basics")
      assert has_element?(view, "#coach-messages li[id^='coach-message-']")

      # A fresh input id clears the field the developer just typed in.
      refute has_element?(view, "#coach-input-0")
      assert has_element?(view, "#coach-input-1")

      view |> element("#coach-proposal-0 button") |> render_click()

      assert has_element?(view, "#coach-proposal-0", "applied")
      assert has_element?(view, "#focus", "Docker")
      assert has_element?(view, "#change-summary", "Put Docker first")
      assert has_element?(view, "#next-step", "Linux")
    end

    test "falls back to reading the message offline and says so", %{view: view} do
      view |> element("#coach-suggestions button", "Start with") |> render_click()
      render_async(view)

      assert has_element?(view, "#coach-messages", "Matched offline")
      assert has_element?(view, "#coach-messages", "AI unavailable")
      assert has_element?(view, "#coach-proposals button", "first")
    end

    test "the focus chip undoes a focus", %{view: view} do
      expect(Mock, :structured, fn _ ->
        llm_answer(%{
          "reply" => "Sure.",
          "changes" => [%{"action" => "focus", "skill" => "Docker", "level" => 0}]
        })
      end)

      view |> form("#coach-form", coach: %{message: "Docker first"}) |> render_submit()
      render_async(view)
      view |> element("#coach-proposal-0 button") |> render_click()
      assert has_element?(view, "#focus", "Docker")

      view |> element("#focus button") |> render_click()
      refute has_element?(view, "#focus")
    end
  end
end
