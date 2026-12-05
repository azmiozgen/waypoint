defmodule Waypoint.Agent.TextTest do
  use ExUnit.Case, async: true

  alias Waypoint.Agent.Text

  doctest Text

  test "never ends an overlong text mid-word" do
    summary =
      "Your Python and SQL give you a head start. You will also need Docker and Linux " <>
        "to deploy and operate a realtime service"

    clipped = Text.clip(summary, 100)

    assert clipped == "Your Python and SQL give you a head start."
    assert String.length(Text.clip(String.duplicate("word ", 100), 50)) <= 50
  end
end
