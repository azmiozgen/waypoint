defmodule Waypoint.Paths.Pace do
  @moduledoc """
  Whether the developer will finish by the date they aimed for, and what keeping that
  date would take.

  The target is a date, not a past rate, so nothing is judged retroactively: a missed
  week, a skill added to the goal or a step marked as known simply moves the estimated
  finish, and pace compares that estimate with the target. When it slips, there are two
  honest answers: more time each week, or a later date.
  """

  alias Waypoint.Paths.Progress

  @max_weekly_minutes 3_000

  defstruct [:status, :target, :eta, :weekly_minutes_needed, days_off: 0]

  @type status :: :no_target | :on_track | :late | :ahead
  @type t :: %__MODULE__{
          status: status(),
          target: Date.t() | nil,
          eta: Date.t() | nil,
          days_off: integer(),
          weekly_minutes_needed: pos_integer() | nil
        }

  @doc """
  Compares the estimated finish with `target`. Late means more than a week after it;
  ahead, more than two weeks before. `weekly_minutes_needed` (when late) is the weekly
  time that finishes the remaining steps by the target, rounded up to 15 minutes; nil
  when the target is less than a week away and no weekly time could make it.
  """
  @spec compute(Progress.t(), Date.t() | nil, Date.t()) :: t()
  def compute(%Progress{eta: eta}, target, _today) when is_nil(eta) or is_nil(target),
    do: %__MODULE__{status: :no_target, target: target, eta: eta}

  def compute(%Progress{eta: eta, remaining_minutes: remaining}, target, today) do
    days_off = Date.diff(eta, target)

    status =
      cond do
        days_off > 7 -> :late
        days_off < -14 -> :ahead
        true -> :on_track
      end

    %__MODULE__{
      status: status,
      target: target,
      eta: eta,
      days_off: days_off,
      weekly_minutes_needed: if(status == :late, do: needed(remaining, target, today))
    }
  end

  defp needed(remaining, target, today) do
    weeks = Date.diff(target, today) / 7

    if weeks >= 1 do
      minutes = ceil(remaining / weeks / 15) * 15
      if minutes <= @max_weekly_minutes, do: minutes
    end
  end
end
