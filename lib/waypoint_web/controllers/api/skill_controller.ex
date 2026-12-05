defmodule WaypointWeb.API.SkillController do
  use WaypointWeb, :controller

  alias Waypoint.Skills

  def index(conn, _params) do
    render(conn, :index, skills: Skills.list_skills())
  end
end
