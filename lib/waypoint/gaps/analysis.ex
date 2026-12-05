defmodule Waypoint.Gaps.Analysis do
  @moduledoc """
  The result of a gap analysis: skills still to learn (`gaps`) and requirements the
  developer already meets (`covered`).
  """

  alias Waypoint.Gaps.Item

  defstruct gaps: [], covered: [], total_minutes: 0

  @type t :: %__MODULE__{gaps: [Item.t()], covered: [Item.t()], total_minutes: non_neg_integer()}
end
