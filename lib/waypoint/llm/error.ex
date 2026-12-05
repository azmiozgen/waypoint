defmodule Waypoint.LLM.Error do
  @moduledoc """
  Why an LLM call did not produce usable output.

  `kind` is what the code branches on and what the UI shows; `message` adds detail
  for the agent activity log. Messages never contain the API key or the prompt.
  """

  @enforce_keys [:kind, :message]
  defstruct [:kind, :message]

  @type kind ::
          :not_configured
          | :timeout
          | :network
          | :rate_limited
          | :overloaded
          | :server_error
          | :auth
          | :bad_request
          | :refused
          | :truncated
          | :invalid_output
          | :crashed

  @type t :: %__MODULE__{kind: kind(), message: String.t()}

  @spec new(kind(), String.t()) :: t()
  def new(kind, message), do: %__MODULE__{kind: kind, message: message}

  @doc "A short, human sentence for the UI."
  @spec describe(t()) :: String.t()
  def describe(%__MODULE__{kind: kind}) do
    case kind do
      :not_configured -> "no API key configured"
      :timeout -> "the model took too long to answer"
      :network -> "could not reach the API"
      :rate_limited -> "rate limited by the API"
      :overloaded -> "the API is overloaded"
      :server_error -> "the API returned a server error"
      :auth -> "the API key was rejected"
      :bad_request -> "the API rejected the request"
      :refused -> "the model declined to answer"
      :truncated -> "the answer was cut off"
      :invalid_output -> "the answer did not pass validation"
      :crashed -> "the call crashed"
    end
  end
end
