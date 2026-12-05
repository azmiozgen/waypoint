defmodule WaypointWeb.ProfileLiveTest do
  use WaypointWeb.ConnCase

  import Mox
  import Phoenix.LiveViewTest

  alias Waypoint.LLM.{Error, Mock}

  @moduletag :capture_log

  setup do
    stub(Mock, :structured, fn _ -> {:error, Error.new(:not_configured, "no key")} end)
    :ok
  end

  test "creates a profile from a goal template", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/profiles/new")

    assert view
           |> form("#profile-form", profile: %{name: "", weekly_minutes: 300})
           |> render_change() =~ "can&#39;t be blank"

    {:ok, plan, _html} =
      view
      |> form("#profile-form", profile: %{name: "Grace", goal_template: "data-engineer"})
      |> render_submit()
      |> follow_redirect(conn)

    assert has_element?(plan, "#gaps li", "Data Engineering")
  end

  test "the demo button creates a profile and opens it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    {:ok, plan, _html} = view |> element("#load-demo") |> render_click() |> follow_redirect(conn)

    assert has_element?(plan, "#profile-skills", "Python")
  end
end
