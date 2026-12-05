defmodule Waypoint.Paths.LearningPath do
  @moduledoc """
  One version of a developer's learning path. Rebuilding the path (after a goal, skill or
  requirement change) creates a new version and deactivates the old one, so the change
  can be explained.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "learning_paths" do
    field :version, :integer
    field :active, :boolean, default: true
    field :total_minutes, :integer, default: 0
    field :change_summary, :map

    belongs_to :profile, Waypoint.Profiles.Profile
    has_many :steps, Waypoint.Paths.Step, preload_order: [asc: :position]

    timestamps(type: :utc_datetime)
  end
end
