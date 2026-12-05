defmodule Waypoint.Skills.GoalTemplate do
  @moduledoc """
  A curated goal (a role or a stack) with the skills and target levels it needs.
  """

  @enforce_keys [:slug, :title, :kind, :keywords, :requirements]
  defstruct [:slug, :title, :kind, :keywords, :requirements]

  @type t :: %__MODULE__{
          slug: String.t(),
          title: String.t(),
          kind: String.t(),
          keywords: [String.t()],
          requirements: [{skill_name :: String.t(), level :: 1..5}]
        }
end
