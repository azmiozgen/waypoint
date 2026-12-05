defmodule WaypointWeb.ChangesetJSON do
  @doc "Renders changeset errors as `%{errors: %{field: [message]}}`."
  def error(%{changeset: changeset}) do
    %{
      errors:
        Ecto.Changeset.traverse_errors(changeset, &WaypointWeb.CoreComponents.translate_error/1)
    }
  end
end
