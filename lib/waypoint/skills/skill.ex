defmodule Waypoint.Skills.Skill do
  @moduledoc """
  A skill from the Proxify skill graph, or a custom skill a user (or the agent) added.

  Graph skills keep their original IDs from `priv/data/skills.json`, so the JSON API
  speaks the same IDs as the taxonomy.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "skills" do
    field :name, :string
    field :custom, :boolean, default: false

    belongs_to :parent, __MODULE__

    timestamps(type: :utc_datetime)
  end

  @doc false
  def custom_changeset(skill, attrs) do
    skill
    |> cast(attrs, [:name])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 60)
    |> put_change(:custom, true)
    |> unique_constraint(:name, name: :skills_lower_name_index)
  end
end
