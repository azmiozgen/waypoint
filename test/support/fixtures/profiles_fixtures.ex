defmodule Waypoint.ProfilesFixtures do
  @moduledoc """
  Test helpers for building profiles with skills.
  """

  alias Waypoint.Profiles

  @doc "Creates a profile; `skills` is a list of `{name, level}` tuples."
  def profile_fixture(attrs \\ %{}, skills \\ []) do
    {:ok, profile} =
      attrs
      |> Enum.into(%{name: "Ada", title: "Data scientist", weekly_minutes: 300})
      |> Profiles.create_profile()

    Enum.reduce(skills, profile, fn {name, level}, profile ->
      {:ok, profile} = Profiles.put_skill(profile, name, level)
      profile
    end)
  end
end
