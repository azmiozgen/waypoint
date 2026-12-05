defmodule Waypoint.Profiles.Profile do
  @moduledoc """
  A developer: who they are, how much time they have, and what they are aiming for.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  alias Waypoint.Profiles.{ProfileSkill, Requirement}

  @goal_kinds ~w(role project stack)

  schema "profiles" do
    field :name, :string
    field :title, :string
    field :years_experience, :integer, default: 0
    field :weekly_minutes, :integer, default: 300
    field :goal_kind, :string, default: "role"
    field :goal_text, :string
    field :goal_template, :string
    field :target_finish_on, :date
    # Set through `Waypoint.Profiles.set_focus/2`, never cast from user params.
    field :focus_skill_ids, {:array, :integer}, default: []

    has_many :skills, ProfileSkill, preload_order: [desc: :level]
    has_many :requirements, Requirement

    timestamps(type: :utc_datetime)
  end

  def goal_kinds, do: @goal_kinds

  @doc false
  def changeset(profile, attrs) do
    profile
    |> cast(attrs, [
      :name,
      :title,
      :years_experience,
      :weekly_minutes,
      :goal_kind,
      :goal_text,
      :goal_template,
      :target_finish_on
    ])
    |> update_change(:goal_text, &String.trim/1)
    |> validate_required([:name, :goal_kind, :weekly_minutes])
    |> validate_length(:name, max: 80)
    |> validate_length(:goal_text, max: 1_000)
    |> validate_inclusion(:goal_kind, @goal_kinds)
    |> validate_number(:years_experience, greater_than_or_equal_to: 0, less_than: 60)
    |> validate_number(:weekly_minutes,
      greater_than_or_equal_to: 20,
      less_than_or_equal_to: 3_000
    )
    |> validate_goal_template()
  end

  defp validate_goal_template(changeset) do
    validate_change(changeset, :goal_template, fn :goal_template, slug ->
      if Waypoint.Skills.Catalog.goal(slug), do: [], else: [goal_template: "is not a known goal"]
    end)
  end
end
