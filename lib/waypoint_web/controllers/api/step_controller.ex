defmodule WaypointWeb.API.StepController do
  use WaypointWeb, :controller

  alias Waypoint.{Paths, Repo}

  action_fallback WaypointWeb.API.FallbackController

  @doc "Marks a step `done`, `skipped` or back to `todo`: `{\"status\": \"done\"}`."
  def update(conn, %{"id" => id, "status" => status}) do
    with {id, ""} <- Integer.parse(id),
         %{} = step <- Repo.get(Paths.Step, id),
         {:ok, step} <- set_status(step, status) do
      render(conn, :show, step: Repo.preload(step, :skill))
    else
      {:error, _} = error -> error
      _ -> {:error, :not_found}
    end
  end

  defp set_status(step, "done"), do: Paths.complete_step(step)
  defp set_status(step, "skipped"), do: Paths.skip_step(step)
  defp set_status(step, "todo"), do: Paths.reopen_step(step)
  defp set_status(_step, _status), do: {:error, :bad_request}
end
