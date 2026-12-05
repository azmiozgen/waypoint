defmodule Waypoint.LLM.SchemaTest do
  use ExUnit.Case, async: true

  import Waypoint.LLM.Schema

  doctest Waypoint.LLM.Schema

  test "nested objects keep their declared order when encoded" do
    json =
      object(steps: array(object(id: integer(), title: string(), body: string())))
      |> Jason.encode!()

    assert json =~ ~s("properties":{"id":{"type":"integer"},"title":{"type":"string"},"body")
    assert json =~ ~s("required":["id","title","body"])
  end

  test "the agent schemas put the anchoring field first" do
    request = Waypoint.Agent.StepTailor.request(%Waypoint.Profiles.Profile{skills: []}, [])
    assert Jason.encode!(request.schema) =~ ~s({"id":{"type":"integer"},"title")
  end
end
