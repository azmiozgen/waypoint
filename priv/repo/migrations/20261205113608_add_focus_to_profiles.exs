defmodule Waypoint.Repo.Migrations.AddFocusToProfiles do
  use Ecto.Migration

  def change do
    alter table(:profiles) do
      # Skills the developer wants first; the planner moves their steps (and the
      # prerequisites those steps need) to the front. Stored as a JSON array.
      add :focus_skill_ids, {:array, :integer}, null: false, default: "[]"
    end
  end
end
