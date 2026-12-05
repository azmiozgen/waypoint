defmodule Waypoint.Repo.Migrations.CreateAgentRuns do
  use Ecto.Migration

  def change do
    create table(:agent_runs) do
      add :profile_id, references(:profiles, on_delete: :delete_all)
      add :purpose, :string, null: false
      add :status, :string, null: false
      add :error, :string
      add :model, :string
      add :latency_ms, :integer
      add :input_tokens, :integer
      add :output_tokens, :integer

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:agent_runs, [:profile_id, :inserted_at])
  end
end
