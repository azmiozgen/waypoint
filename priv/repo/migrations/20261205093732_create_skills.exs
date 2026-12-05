defmodule Waypoint.Repo.Migrations.CreateSkills do
  use Ecto.Migration

  def change do
    create table(:skills) do
      add :name, :string, null: false
      add :parent_id, references(:skills, on_delete: :nilify_all)
      add :custom, :boolean, null: false, default: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:skills, ["lower(name)"], name: :skills_lower_name_index)
    create index(:skills, [:parent_id])
  end
end
