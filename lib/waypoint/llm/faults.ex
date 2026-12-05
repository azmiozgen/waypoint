defmodule Waypoint.LLM.Faults do
  @moduledoc """
  Simulated LLM outages, switched on at runtime from the UI or in tests.

  This exists so the fallback paths can be shown working on demand, without waiting for
  a real outage: `:timeout` hangs like a stalled connection, `:server_error` returns a
  529 overloaded error, `:malformed` returns JSON that fails validation.
  """

  alias Waypoint.LLM.Error

  @key {__MODULE__, :mode}
  @modes [:none, :timeout, :server_error, :malformed]

  @type mode :: :none | :timeout | :server_error | :malformed

  @spec modes() :: [mode()]
  def modes, do: @modes

  @spec current() :: mode()
  def current, do: :persistent_term.get(@key, :none)

  @spec set(mode()) :: :ok
  def set(mode) when mode in @modes, do: :persistent_term.put(@key, mode)

  @doc false
  @spec simulate(mode()) :: {:ok, Waypoint.LLM.response()} | {:error, Error.t()}
  def simulate(:timeout) do
    Process.sleep(:infinity)
  end

  def simulate(:server_error) do
    {:error, Error.new(:overloaded, "simulated outage: HTTP 529 overloaded_error")}
  end

  def simulate(:malformed) do
    {:ok,
     %{
       data: %{"unexpected" => "simulated malformed output"},
       model: "simulated",
       input_tokens: 0,
       output_tokens: 0
     }}
  end
end
