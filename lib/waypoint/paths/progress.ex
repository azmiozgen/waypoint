defmodule Waypoint.Paths.Progress do
  @moduledoc """
  Where a developer stands on their path: what's done, what's next, and when they'll
  finish at their weekly pace.
  """

  alias Waypoint.Paths.{LearningPath, Step}

  defstruct [:next_step, :eta, done: 0, total: 0, remaining_minutes: 0, percent: 0]

  @type t :: %__MODULE__{
          next_step: Step.t() | nil,
          eta: Date.t() | nil,
          done: non_neg_integer(),
          total: non_neg_integer(),
          remaining_minutes: non_neg_integer(),
          percent: 0..100
        }

  @spec compute(LearningPath.t(), pos_integer(), Date.t()) :: t()
  def compute(%LearningPath{steps: steps}, weekly_minutes, today \\ Date.utc_today()) do
    todo = Enum.filter(steps, &(&1.status == "todo"))
    remaining = Enum.sum_by(todo, & &1.estimated_minutes)
    total = length(steps)
    done = total - length(todo)

    %__MODULE__{
      next_step: List.first(todo),
      done: done,
      total: total,
      remaining_minutes: remaining,
      percent: if(total == 0, do: 100, else: div(done * 100, total)),
      eta: eta(remaining, weekly_minutes, today)
    }
  end

  defp eta(0, _weekly_minutes, _today), do: nil

  defp eta(remaining, weekly_minutes, today) do
    Date.add(today, ceil(remaining / weekly_minutes * 7))
  end
end
