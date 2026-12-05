defmodule WaypointWeb.API.FallbackController do
  @moduledoc """
  Turns `{:error, ...}` results from API actions into JSON error responses.
  """
  use WaypointWeb, :controller

  def call(conn, {:error, %Ecto.Changeset{} = changeset}) do
    conn
    |> put_status(:unprocessable_entity)
    |> put_view(json: WaypointWeb.ChangesetJSON)
    |> render(:error, changeset: changeset)
  end

  def call(conn, {:error, :not_found}) do
    conn
    |> put_status(:not_found)
    |> put_view(json: WaypointWeb.ErrorJSON)
    |> render(:"404")
  end

  def call(conn, {:error, :bad_request}) do
    conn
    |> put_status(:bad_request)
    |> put_view(json: WaypointWeb.ErrorJSON)
    |> render(:"400")
  end
end
