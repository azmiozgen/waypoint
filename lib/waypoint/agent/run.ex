defmodule Waypoint.Agent.Run do
  @moduledoc """
  A record of one agent call: what it was for, whether it worked, how long it took and
  what it cost in tokens. Shown in the UI's agent activity panel. Never stores prompts
  or keys.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "agent_runs" do
    field :purpose, :string
    field :status, :string
    field :error, :string
    field :model, :string
    field :latency_ms, :integer
    field :input_tokens, :integer
    field :output_tokens, :integer

    belongs_to :profile, Waypoint.Profiles.Profile

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
