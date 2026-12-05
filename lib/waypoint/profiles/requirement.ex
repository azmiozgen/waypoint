defmodule Waypoint.Profiles.Requirement do
  @moduledoc """
  A skill the developer's goal needs, at a target level.

  `source` records where it came from: a goal `template`, the `agent` interpreting a
  free-text goal, or the `user` adding it by hand. Removing a template or agent
  requirement only marks it `removed`, so rebuilding from the same goal does not bring it
  back.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @sources ~w(template agent user)

  schema "requirements" do
    field :target_level, :integer
    field :source, :string
    field :rationale, :string
    field :removed, :boolean, default: false

    belongs_to :profile, Waypoint.Profiles.Profile
    belongs_to :skill, Waypoint.Skills.Skill

    timestamps(type: :utc_datetime)
  end

  def sources, do: @sources

  @doc false
  def changeset(requirement, attrs) do
    requirement
    |> cast(attrs, [:target_level, :source, :rationale, :removed])
    |> validate_required([:target_level, :source])
    |> validate_inclusion(:target_level, 1..5)
    |> validate_inclusion(:source, @sources)
    |> validate_length(:rationale, max: 500)
    |> unique_constraint([:profile_id, :skill_id])
  end
end
