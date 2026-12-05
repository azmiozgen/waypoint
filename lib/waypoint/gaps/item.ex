defmodule Waypoint.Gaps.Item do
  @moduledoc """
  One skill in a gap analysis: where the developer is, where the goal needs them, why,
  and roughly how long closing the gap takes.

  `source` is `"template"`, `"agent"` or `"user"` for requirements of the goal, and
  `"prerequisite"` for skills pulled in because a required skill builds on them.
  """

  @enforce_keys [:skill_id, :skill_name, :current_level, :target_level, :source]
  defstruct [
    :skill_id,
    :skill_name,
    :current_level,
    :target_level,
    :source,
    :rationale,
    :requirement_id,
    :transfer,
    required_by: [],
    minutes: 0
  ]

  @type t :: %__MODULE__{
          skill_id: pos_integer(),
          skill_name: String.t(),
          current_level: 0..5,
          target_level: 1..5,
          source: String.t(),
          rationale: String.t() | nil,
          requirement_id: pos_integer() | nil,
          transfer: Waypoint.Skills.Graph.transfer() | nil,
          required_by: [String.t()],
          minutes: non_neg_integer()
        }
end
