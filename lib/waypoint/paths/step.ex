defmodule Waypoint.Paths.Step do
  @moduledoc """
  One step of a learning path: take one skill up one level.

  `tailored` is true once the agent has rewritten the generic text for this developer.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @statuses ~w(todo done skipped)

  schema "steps" do
    field :level, :integer
    field :position, :integer
    field :title, :string
    field :body, :string
    field :exercise, :string
    field :transfer_note, :string
    field :estimated_minutes, :integer
    field :status, :string, default: "todo"
    field :completed_at, :utc_datetime
    field :tailored, :boolean, default: false

    belongs_to :learning_path, Waypoint.Paths.LearningPath
    belongs_to :skill, Waypoint.Skills.Skill

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses

  @doc false
  def status_changeset(step, status) when status in @statuses do
    completed_at = if status == "todo", do: nil, else: DateTime.utc_now(:second)
    change(step, status: status, completed_at: completed_at)
  end

  @doc "Applies text the agent wrote for this developer."
  def tailor_changeset(step, attrs) do
    step
    |> cast(attrs, [:title, :body, :exercise])
    |> validate_required([:title, :body])
    |> validate_length(:title, max: 120)
    |> validate_length(:body, max: 2_000)
    |> validate_length(:exercise, max: 1_000)
    |> put_change(:tailored, true)
  end
end
