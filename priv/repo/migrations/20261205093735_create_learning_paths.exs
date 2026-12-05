defmodule Waypoint.Repo.Migrations.CreateLearningPaths do
  use Ecto.Migration

  def change do
    create table(:learning_paths) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :version, :integer, null: false
      add :active, :boolean, null: false, default: true
      add :total_minutes, :integer, null: false, default: 0
      add :change_summary, :map

      timestamps(type: :utc_datetime)
    end

    create unique_index(:learning_paths, [:profile_id, :version])

    create table(:steps) do
      add :learning_path_id, references(:learning_paths, on_delete: :delete_all), null: false
      add :skill_id, references(:skills, on_delete: :delete_all), null: false
      add :level, :integer, null: false
      add :position, :integer, null: false
      add :title, :string, null: false
      add :body, :text, null: false
      add :exercise, :text
      add :transfer_note, :string
      add :estimated_minutes, :integer, null: false
      add :status, :string, null: false, default: "todo"
      add :completed_at, :utc_datetime
      add :tailored, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create index(:steps, [:learning_path_id, :position])
  end
end
