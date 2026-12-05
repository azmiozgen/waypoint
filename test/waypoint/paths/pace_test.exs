defmodule Waypoint.Paths.PaceTest do
  use ExUnit.Case, async: true

  alias Waypoint.Paths.{Pace, Progress}

  @today ~D[2026-12-05]

  defp pace(eta_in_days, target_in_days, remaining \\ 1_200) do
    progress = %Progress{eta: Date.add(@today, eta_in_days), remaining_minutes: remaining}
    Pace.compute(progress, target_in_days && Date.add(@today, target_in_days), @today)
  end

  test "no verdict without a target or without remaining work" do
    assert %Pace{status: :no_target} = pace(70, nil)

    assert %Pace{status: :no_target} =
             Pace.compute(%Progress{eta: nil}, Date.add(@today, 10), @today)
  end

  test "within a week late or two weeks early is on track" do
    assert %Pace{status: :on_track, weekly_minutes_needed: nil} = pace(77, 70)
    assert %Pace{status: :on_track} = pace(56, 70)
  end

  test "late: the weekly time that keeps the date, rounded up to 15 minutes" do
    # 20 h left, target in 4 weeks: 300 min a week.
    assert %Pace{status: :late, days_off: 42, weekly_minutes_needed: 300} = pace(70, 28)
    # 20 h left, target in 3 weeks: 400 -> 405.
    assert %Pace{weekly_minutes_needed: 405} = pace(70, 21)
  end

  test "no weekly time is offered when the target is under a week away or out of reach" do
    assert %Pace{status: :late, weekly_minutes_needed: nil} = pace(70, 5)
    assert %Pace{status: :late, weekly_minutes_needed: nil} = pace(700, 7, 60_000)
  end

  test "ahead by more than two weeks" do
    assert %Pace{status: :ahead, days_off: -21} = pace(49, 70)
  end
end
