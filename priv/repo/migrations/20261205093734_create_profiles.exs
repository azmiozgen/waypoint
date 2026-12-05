defmodule Waypoint.Repo.Migrations.CreateProfiles do
  use Ecto.Migration

  def change do
    create table(:profiles) do
      add :name, :string, null: false
      add :title, :string
      add :years_experience, :integer, null: false, default: 0
      add :weekly_minutes, :integer, null: false, default: 300
      add :goal_kind, :string, null: false, default: "role"
      add :goal_text, :text
      add :goal_template, :string

      timestamps(type: :utc_datetime)
    end

    create table(:profile_skills) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :skill_id, references(:skills, on_delete: :delete_all), null: false
      add :level, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:profile_skills, [:profile_id, :skill_id])

    create table(:requirements) do
      add :profile_id, references(:profiles, on_delete: :delete_all), null: false
      add :skill_id, references(:skills, on_delete: :delete_all), null: false
      add :target_level, :integer, null: false
      add :source, :string, null: false
      add :rationale, :text
      add :removed, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:requirements, [:profile_id, :skill_id])
  end
end
