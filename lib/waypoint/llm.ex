defmodule Waypoint.LLM do
  @moduledoc """
  The only door to a language model.

  Callers send a `t:request/0` (system prompt, user prompt, JSON schema) and get either
  structured data back or a `Waypoint.LLM.Error` saying exactly what went wrong. The
  adapter is configured with `config :waypoint, :llm_adapter`; tests use a Mox mock.

  `Waypoint.LLM.Faults` can switch on a simulated outage at runtime, which is applied
  here, in front of whichever adapter is configured.
  """

  alias Waypoint.LLM.{Error, Faults}

  @type request :: %{
          required(:system) => String.t(),
          required(:prompt) => String.t(),
          required(:schema) => Waypoint.LLM.Schema.t(),
          optional(:max_tokens) => pos_integer()
        }

  @type response :: %{
          data: map(),
          model: String.t() | nil,
          input_tokens: non_neg_integer() | nil,
          output_tokens: non_neg_integer() | nil
        }

  @doc "Asks the model for JSON matching `request.schema`."
  @callback structured(request()) :: {:ok, response()} | {:error, Error.t()}

  @spec structured(request()) :: {:ok, response()} | {:error, Error.t()}
  def structured(request) do
    case Faults.current() do
      :none -> adapter().structured(request)
      fault -> Faults.simulate(fault)
    end
  end

  @doc "Whether the configured adapter can make calls at all (e.g. an API key is set)."
  @spec configured?() :: boolean()
  def configured? do
    adapter = adapter()

    Code.ensure_loaded?(adapter) and
      (not function_exported?(adapter, :configured?, 0) or adapter.configured?())
  end

  defp adapter, do: Application.fetch_env!(:waypoint, :llm_adapter)
end
