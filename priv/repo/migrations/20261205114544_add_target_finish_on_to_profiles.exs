defmodule Waypoint.Repo.Migrations.AddTargetFinishOnToProfiles do
  use Ecto.Migration

  def change do
    alter table(:profiles) do
      # The date the developer means to finish by. Set from the first non-empty plan's
      # estimate unless they choose one; pace compares the live estimate against it.
      add :target_finish_on, :date
    end
  end
end
