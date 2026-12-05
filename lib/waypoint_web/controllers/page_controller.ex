defmodule WaypointWeb.PageController do
  use WaypointWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
