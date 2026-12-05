defmodule Waypoint.LLM.Anthropic do
  @moduledoc """
  `Waypoint.LLM` adapter for the Claude Messages API, over Req.

  Elixir has no official Anthropic SDK, so this is the documented raw HTTP request:
  structured output through `output_config.format`, server-side refusal fallbacks
  (`fallbacks: "default"`), Req's retries for transient failures (honouring
  `retry-after`), and every failure mapped to a `Waypoint.LLM.Error`.

  Responses are streamed. That is not for showing partial text: `:idle_timeout` applies
  to each chunk, so a connection that goes silent fails in seconds, while a slow answer
  that keeps streaming is never cut off. The events are folded back into one message by
  `Waypoint.LLM.Anthropic.Stream`. Errors the API sends mid-stream (an
  `overloaded_error` inside an HTTP 200) are retried like their HTTP equivalents.
  """

  @behaviour Waypoint.LLM

  alias Waypoint.LLM.Anthropic.Stream
  alias Waypoint.LLM.Error

  @url "https://api.anthropic.com/v1/messages"
  @api_version "2026-10-21"
  @fallback_beta "server-side-fallback-2026-07-01"
  @retry_statuses [408, 429, 500, 502, 503, 504, 529]
  @retry_stream_errors ["overloaded_error", "api_error"]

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
      fallbacks: "default",
      stream: true
    }

    [
      url: @url,
      json: body,
      headers: [
        {"x-api-key", api_key},
        {"anthropic-version", @api_version},
        {"anthropic-beta", @fallback_beta}
      ],
      receive_timeout: Keyword.get(config, :idle_timeout, 15_000),
      into: &collect/2,
      retry: &retry?/2,
      max_retries: Keyword.get(config, :max_retries, 2)
    ]
    |> Keyword.merge(Keyword.get(config, :req_options, []))
    |> Req.new()
    |> Req.post()
    |> handle_response()
  end

  defp collect({:data, chunk}, {request, response}) do
    {:cont, {request, Req.Response.update_private(response, :chunks, [chunk], &[chunk | &1])}}
  end

  defp raw_body(%Req.Response{} = response) do
    response |> Req.Response.get_private(:chunks, []) |> Enum.reverse() |> IO.iodata_to_binary()
  end

  defp retry?(_request, %Req.Response{status: 200} = response) do
    match?(
      {:error, type, _} when type in @retry_stream_errors,
      Stream.to_message(raw_body(response))
    )
  end

  defp retry?(_request, %Req.Response{status: status}), do: status in @retry_statuses
  defp retry?(_request, %Req.TransportError{reason: reason}), do: reason in [:timeout, :closed]
  defp retry?(_request, _other), do: false

  defp handle_response({:ok, %Req.Response{status: 200} = response}) do
    case Stream.to_message(raw_body(response)) do
      {:ok, message} ->
        parse(message)

      {:error, type, message} ->
        {:error, Error.new(stream_error_kind(type), "#{type}: #{message}")}
    end
  end

  defp handle_response({:ok, %Req.Response{status: status} = response}) do
    body =
      case JSON.decode(raw_body(response)) do
        {:ok, decoded} -> decoded
        {:error, _} -> nil
      end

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
    {:error, Error.new(:timeout, "the connection went silent (idle timeout)")}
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
    case Enum.find_value(answer_candidates(content), &decode_object/1) do
      nil ->
        {:error, Error.new(:invalid_output, "response text is not a JSON object")}

      data ->
        usage = Map.get(body, "usage", %{})

        {:ok,
         %{
           data: data,
           model: body["model"],
           input_tokens: usage["input_tokens"],
           output_tokens: usage["output_tokens"]
         }}
    end
  end

  defp parse(_body), do: {:error, Error.new(:invalid_output, "unexpected response shape")}

  # After a server-side fallback the answer is normally the text after the last
  # `fallback` block; all the text together is the second guess.
  defp answer_candidates(content) do
    after_fallback =
      content |> Enum.reverse() |> Enum.take_while(&(&1["type"] != "fallback")) |> Enum.reverse()

    Enum.uniq([text_of(after_fallback), text_of(content)])
  end

  defp text_of(blocks), do: for(%{"type" => "text", "text" => text} <- blocks, into: "", do: text)

  defp decode_object(text) do
    case JSON.decode(text) do
      {:ok, data} when is_map(data) -> data
      _ -> nil
    end
  end

  defp stream_error_kind("overloaded_error"), do: :overloaded
  defp stream_error_kind("rate_limit_error"), do: :rate_limited
  defp stream_error_kind("incomplete_stream"), do: :network
  defp stream_error_kind(_type), do: :server_error

  defp api_error_message(%{"error" => %{"message" => message}}), do: message
  defp api_error_message(_body), do: "no error message"
end
