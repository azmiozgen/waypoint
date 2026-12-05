defmodule Waypoint.LLM.Anthropic.Stream do
  @moduledoc """
  Folds a Messages API server-sent event stream into the message it describes.

  The adapter streams so it can tell a stalled connection (no bytes for a while) from a
  slow but working answer. The events are then rebuilt into the same shape a
  non-streaming response has, so the rest of the adapter parses one format.

  Handled events: `message_start`, `content_block_start`, `content_block_delta`
  (`text_delta`; other delta types are ignored), `message_delta`, and `error`, which can
  arrive mid-stream inside an HTTP 200. `ping`, the `*_stop` events and unknown types are
  skipped. A server-side fallback shows up as an ordinary content block of type
  `"fallback"`, kept in place.
  """

  @type message :: %{String.t() => term()}

  @doc """
  Rebuilds the message from a raw event stream. Returns `{:error, type, message}` for a
  mid-stream `error` event, with the API's error type (`"overloaded_error"`, ...).

      iex> sse = ~s(event: message_start\\ndata: {"type":"message_start","message":{"model":"m","content":[],"usage":{"input_tokens":3}}}\\n\\n) <>
      ...>   ~s(event: content_block_start\\ndata: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}\\n\\n) <>
      ...>   ~s(event: content_block_delta\\ndata: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"{}"}}\\n\\n) <>
      ...>   ~s(event: message_delta\\ndata: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":2}}\\n\\n)
      iex> Waypoint.LLM.Anthropic.Stream.to_message(sse)
      {:ok, %{"model" => "m", "stop_reason" => "end_turn",
              "content" => [%{"type" => "text", "text" => "{}"}],
              "usage" => %{"input_tokens" => 3, "output_tokens" => 2}}}
  """
  @spec to_message(binary()) :: {:ok, message()} | {:error, String.t(), String.t()}
  def to_message(raw) when is_binary(raw) do
    raw
    |> events()
    |> Enum.reduce_while({%{}, %{}}, &apply_event/2)
    |> case do
      {:error, _type, _message} = error ->
        error

      {message, _blocks} when message == %{} ->
        {:error, "incomplete_stream", "the stream ended before message_start"}

      {message, blocks} ->
        content = blocks |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))
        {:ok, Map.put(message, "content", content)}
    end
  end

  defp events(raw) do
    raw
    |> String.replace("\r\n", "\n")
    |> String.split("\n\n", trim: true)
    |> Enum.flat_map(fn event ->
      data =
        for "data:" <> line <- String.split(event, "\n"), into: "", do: String.trim_leading(line)

      case JSON.decode(data) do
        {:ok, %{"type" => _} = decoded} -> [decoded]
        _ -> []
      end
    end)
  end

  defp apply_event(%{"type" => "message_start", "message" => message}, {_message, blocks}) do
    {:cont, {Map.take(message, ["model", "stop_reason", "usage"]), blocks}}
  end

  defp apply_event(%{"type" => "content_block_start", "index" => i} = event, {message, blocks}) do
    {:cont, {message, Map.put(blocks, i, event["content_block"])}}
  end

  defp apply_event(
         %{"type" => "content_block_delta", "index" => i, "delta" => %{"type" => "text_delta"}} =
           event,
         {message, blocks}
       ) do
    blocks =
      Map.update(blocks, i, %{"type" => "text", "text" => event["delta"]["text"]}, fn block ->
        Map.update(block, "text", event["delta"]["text"], &(&1 <> event["delta"]["text"]))
      end)

    {:cont, {message, blocks}}
  end

  defp apply_event(%{"type" => "message_delta"} = event, {message, blocks}) do
    message =
      message
      |> Map.merge(Map.take(event["delta"] || %{}, ["stop_reason"]))
      |> Map.update("usage", event["usage"] || %{}, &Map.merge(&1, event["usage"] || %{}))

    {:cont, {message, blocks}}
  end

  defp apply_event(%{"type" => "error", "error" => error}, _acc) do
    {:halt, {:error, error["type"] || "error", error["message"] || "stream error"}}
  end

  defp apply_event(_other, acc), do: {:cont, acc}
end
