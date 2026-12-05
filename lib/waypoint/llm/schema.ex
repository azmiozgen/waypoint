defmodule Waypoint.LLM.Schema do
  @moduledoc """
  Builds JSON schemas for structured output, keeping properties in the order given.

  The model writes properties in schema order, so the order is part of the prompt: put
  the fields that anchor an answer (an id, a skill name) before the long prose. Elixir
  maps don't keep insertion order (small ones encode alphabetically), so objects are
  built as `Jason.OrderedObject`s. Every property is required, and no others are
  allowed, as structured output expects.

  With alphabetical keys, a step entry started with `"body"` before its `"id"`, and
  about half the live answers were empty stubs such as
  `{"body": "", "exercise": "", "id": 163, "title": ""}`. In declared order, none were.
  """

  @type t :: map() | Jason.OrderedObject.t()

  @doc """
  An object whose properties are all required, in the given order.

      iex> import Waypoint.LLM.Schema
      iex> object(id: integer(), title: string()) |> Jason.encode!()
      ~s({"type":"object","properties":{"id":{"type":"integer"},"title":{"type":"string"}},"required":["id","title"],"additionalProperties":false})
  """
  @spec object(keyword(t())) :: Jason.OrderedObject.t()
  def object([_ | _] = properties) do
    names = Enum.map(properties, fn {name, _schema} -> Atom.to_string(name) end)

    Jason.OrderedObject.new([
      {"type", "object"},
      {"properties", Jason.OrderedObject.new(Enum.zip(names, Keyword.values(properties)))},
      {"required", names},
      {"additionalProperties", false}
    ])
  end

  @spec array(t()) :: map()
  def array(items), do: %{"type" => "array", "items" => items}

  @spec string() :: map()
  def string, do: %{"type" => "string"}

  @spec integer() :: map()
  def integer, do: %{"type" => "integer"}

  @doc "A string limited to the given values."
  @spec string_enum([String.t()]) :: map()
  def string_enum(values), do: %{"type" => "string", "enum" => values}

  @doc "An integer limited to the given values."
  @spec integer_enum([integer()]) :: map()
  def integer_enum(values), do: %{"type" => "integer", "enum" => values}
end
