defmodule WaypointWeb.API.ProfileControllerTest do
  use WaypointWeb.ConnCase

  @moduletag :capture_log

  import Mox

  alias Waypoint.LLM.{Error, Mock}

  setup :verify_on_exit!

  @create %{
    "profile" => %{
      "name" => "Lin",
      "goal_template" => "devops",
      "weekly_minutes" => 240,
      "skills" => [%{"name" => "Linux", "level" => 4}, %{"name" => "Rust", "level" => 2}]
    }
  }

  test "full flow: create, gaps, path, complete a step", %{conn: conn} do
    conn = post(conn, ~p"/api/profiles", @create)
    assert %{"id" => id, "skills" => skills} = json_response(conn, 201)["data"]
    assert %{"name" => "Rust", "level" => 2} = Enum.find(skills, &(&1["name"] == "Rust"))

    gaps = json_response(get(build_conn(), ~p"/api/profiles/#{id}/gaps"), 200)["data"]
    assert Enum.any?(gaps["gaps"], &(&1["name"] == "Kubernetes"))
    assert Enum.any?(gaps["covered"], &(&1["name"] == "Linux"))

    path = json_response(get(build_conn(), ~p"/api/profiles/#{id}/path"), 200)["data"]
    next_id = path["progress"]["next_step_id"]
    assert path["progress"]["done"] == 0

    step =
      json_response(patch(build_conn(), ~p"/api/steps/#{next_id}", %{"status" => "done"}), 200)[
        "data"
      ]

    assert step["status"] == "done"

    path = json_response(get(build_conn(), ~p"/api/profiles/#{id}/path"), 200)["data"]
    assert path["progress"]["done"] == 1
    assert path["progress"]["next_step_id"] != next_id
  end

  test "interpret reports when the agent fell back", %{conn: conn} do
    expect(Mock, :structured, fn _ -> {:error, Error.new(:timeout, "slow")} end)

    conn =
      post(conn, ~p"/api/profiles", %{
        "profile" => %{"name" => "Ola", "goal_text" => "devops with kubernetes"}
      })

    id = json_response(conn, 201)["data"]["id"]

    data = json_response(post(build_conn(), ~p"/api/profiles/#{id}/interpret"), 200)["data"]

    assert data["source"] == "fallback"
    assert data["error"]["kind"] == "timeout"
    assert data["path"]["steps"] != []
  end

  test "validation and lookup errors are JSON", %{conn: conn} do
    assert %{"errors" => %{"name" => _}} =
             json_response(post(conn, ~p"/api/profiles", %{"profile" => %{"name" => ""}}), 422)

    assert json_response(get(build_conn(), ~p"/api/profiles/999999"), 404)
    assert json_response(patch(build_conn(), ~p"/api/steps/1", %{"status" => "nope"}), 404)
  end
end
