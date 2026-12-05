defmodule Waypoint.Agent.Outcome do
  @moduledoc """
  What an agent feature produced, and whether the LLM or the offline fallback produced
  it. The UI uses `source` and `error` to say so plainly.
  """

  alias Waypoint.LLM.Error

  @enforce_keys [:source, :result]
  defstruct [:source, :result, :error]

  @type t(result) :: %__MODULE__{
          source: :agent | :fallback,
          result: result,
          error: Error.t() | nil
        }
  @type t :: t(term())

  @spec agent(term()) :: t()
  def agent(result), do: %__MODULE__{source: :agent, result: result}

  @spec fallback(term(), Error.t()) :: t()
  def fallback(result, %Error{} = error),
    do: %__MODULE__{source: :fallback, result: result, error: error}
end
