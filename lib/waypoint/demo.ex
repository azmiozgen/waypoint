defmodule Waypoint.Demo do
  @moduledoc """
  A ready-made profile for trying Waypoint in one click: a Python data scientist who
  wants to move to backend work in Elixir. No goal requirements are set, so opening the
  profile shows the agent (or its offline fallback) interpreting the goal.
  """

  alias Waypoint.Profiles

  @skills [
    {"Python", 4},
    {"Pandas", 4},
    {"NumPy", 4},
    {"Machine Learning", 3},
    {"SQL", 3},
    {"MySQL", 3},
    {"Git", 3},
    {"Docker", 2},
    {"Linux", 2}
  ]

  @spec create_profile!() :: Profiles.Profile.t()
  def create_profile! do
    {:ok, profile} =
      Profiles.create_profile(%{
        name: "Demo: data scientist to Elixir",
        title: "Data scientist",
        years_experience: 5,
        weekly_minutes: 300,
        goal_kind: "stack",
        goal_text:
          "Move from data science to backend development in Elixir: build and run a " <>
            "realtime web service with Phoenix and PostgreSQL."
      })

    Enum.reduce(@skills, profile, fn {name, level}, profile ->
      {:ok, profile} = Profiles.put_skill(profile, name, level)
      profile
    end)
  end
end
