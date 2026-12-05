defmodule Waypoint.LLM.Anthropic do
  @moduledoc """
  `Waypoint.LLM` adapter for the Claude Messages API, over Req.

  Elixir has no official Anthropic SDK, so this is the documented raw HTTP request:
  structured output through `output_config.format`, server-side refusal fallbacks
  (`fallbacks: "default"`), Req's retries for transient failures (honouring
  `retry-after`), and every failure mapped to a `Waypoint.LLM.Error`.
  """

  @behaviour Waypoint.LLM

  alias Waypoint.LLM.Error

  @url "https://api.anthropic.com/v1/messages"
  @api_version "2026-10-21"
  @fallback_beta "server-side-fallback-2026-07-01"
  @retry_statuses [408, 429, 500, 502, 503, 504, 529]

  @impl Waypoint.LLM
  def structured(request) do
    config = Application.get_env(:waypoint, __MODULE__, [])

    case config[:api_key] do
      key when is_binary(key) and key != "" -> post(request, key, config)
      _ -> {:error, Error.new(:not_configured, "ANTHROPIC_API_KEY is not set")}
    end
  end

  @doc "True when an API key is configured."
  def configured? do
    key = Application.get_env(:waypoint, __MODULE__, [])[:api_key]
    is_binary(key) and key != ""
  end

  defp post(request, api_key, config) do
    body = %{
      model: Keyword.fetch!(config, :model),
      max_tokens: Map.get(request, :max_tokens, 8_000),
      system: request.system,
      messages: [%{role: "user", content: request.prompt}],
      output_config: %{
        effort: Keyword.get(config, :effort, "low"),
        format: %{type: "json_schema", schema: request.schema}
      },
      fallbacks: "default"
    }

    [
      url: @url,
      json: body,
      headers: [
        {"x-api-key", api_key},
        {"anthropic-version", @api_version},
        {"anthropic-beta", @fallback_beta}
      ],
      receive_timeout: Keyword.get(config, :receive_timeout, 45_000),
      retry: &retry?/2,
      max_retries: Keyword.get(config, :max_retries, 2)
    ]
    |> Keyword.merge(Keyword.get(config, :req_options, []))
    |> Req.new()
    |> Req.post()
    |> handle_response()
  end

  defp retry?(_request, %Req.Response{status: status}), do: status in @retry_statuses
  defp retry?(_request, %Req.TransportError{reason: reason}), do: reason in [:timeout, :closed]
  defp retry?(_request, _other), do: false

  defp handle_response({:ok, %Req.Response{status: 200, body: body}}), do: parse(body)

  defp handle_response({:ok, %Req.Response{status: status, body: body}}) do
    kind =
      case status do
        status when status in [401, 403] -> :auth
        429 -> :rate_limited
        529 -> :overloaded
        status when status >= 500 -> :server_error
        _ -> :bad_request
      end

    {:error, Error.new(kind, "HTTP #{status}: #{api_error_message(body)}")}
  end

  defp handle_response({:error, %Req.TransportError{reason: :timeout}}) do
    {:error, Error.new(:timeout, "no response before the receive timeout")}
  end

  defp handle_response({:error, exception}) do
    {:error, Error.new(:network, Exception.message(exception))}
  end

  defp parse(%{"stop_reason" => "refusal"}) do
    {:error, Error.new(:refused, "stop_reason: refusal")}
  end

  defp parse(%{"stop_reason" => "max_tokens"}) do
    {:error, Error.new(:truncated, "stop_reason: max_tokens")}
  end

  defp parse(%{"content" => content} = body) when is_list(content) do
    text = for %{"type" => "text", "text" => text} <- content, into: "", do: text

    case JSON.decode(text) do
      {:ok, data} when is_map(data) ->
        usage = Map.get(body, "usage", %{})

        {:ok,
         %{
           data: data,
           model: body["model"],
           input_tokens: usage["input_tokens"],
           output_tokens: usage["output_tokens"]
         }}

      _ ->
        {:error, Error.new(:invalid_output, "response text is not a JSON object")}
    end
  end

  defp parse(_body), do: {:error, Error.new(:invalid_output, "unexpected response shape")}

  defp api_error_message(%{"error" => %{"message" => message}}), do: message
  defp api_error_message(_body), do: "no error message"
end
