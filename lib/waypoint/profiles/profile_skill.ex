defmodule Waypoint.Profiles.ProfileSkill do
  @moduledoc """
  A skill the developer has, at a level from 1 (aware) to 5 (expert).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "profile_skills" do
    field :level, :integer

    belongs_to :profile, Waypoint.Profiles.Profile
    belongs_to :skill, Waypoint.Skills.Skill

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(profile_skill, attrs) do
    profile_skill
    |> cast(attrs, [:level])
    |> validate_required([:level])
    |> validate_inclusion(:level, 1..5)
    |> unique_constraint([:profile_id, :skill_id])
  end
end
