defmodule Waypoint.LLM.AnthropicTest do
  use ExUnit.Case

  alias Waypoint.LLM.{Anthropic, Error}

  @request %{system: "sys", prompt: "hello", schema: %{"type" => "object"}, max_tokens: 100}

  defp reply(conn, status, body), do: conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)

  defp sse(events) do
    Enum.map_join(events, fn event ->
      "event: #{event["type"]}\ndata: #{JSON.encode!(event)}\n\n"
    end)
  end

  defp stream(conn, events) do
    conn
    |> Plug.Conn.put_resp_content_type("text/event-stream")
    |> Plug.Conn.send_resp(200, sse(events))
  end

  defp text_block(index, text) do
    {first, rest} = String.split_at(text, div(String.length(text), 2))

    [
      %{
        "type" => "content_block_start",
        "index" => index,
        "content_block" => %{"type" => "text", "text" => ""}
      },
      %{
        "type" => "content_block_delta",
        "index" => index,
        "delta" => %{"type" => "text_delta", "text" => first}
      },
      %{
        "type" => "content_block_delta",
        "index" => index,
        "delta" => %{"type" => "text_delta", "text" => rest}
      },
      %{"type" => "content_block_stop", "index" => index}
    ]
  end

  defp message(blocks, stop_reason \\ "end_turn") do
    [
      %{
        "type" => "message_start",
        "message" => %{
          "model" => "claude-opus-5-5",
          "content" => [],
          "usage" => %{"input_tokens" => 12}
        }
      },
      %{"type" => "ping"}
    ] ++
      blocks ++
      [
        %{
          "type" => "message_delta",
          "delta" => %{"stop_reason" => stop_reason},
          "usage" => %{"output_tokens" => 34}
        },
        %{"type" => "message_stop"}
      ]
  end

  defp overloaded do
    [
      %{"type" => "message_start", "message" => %{"model" => "claude-opus-5-5", "content" => []}},
      %{"type" => "error", "error" => %{"type" => "overloaded_error", "message" => "Overloaded"}}
    ]
  end

  test "streams a structured-output request and rebuilds the JSON answer" do
    Req.Test.stub(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = JSON.decode!(raw)

      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["test-key"]
      assert Plug.Conn.get_req_header(conn, "anthropic-version") == ["2026-10-21"]

      assert body["output_config"]["format"] == %{
               "type" => "json_schema",
               "schema" => %{"type" => "object"}
             }

      assert body["stream"] == true
      assert body["fallbacks"] == "default"
      assert [%{"role" => "user", "content" => "hello"}] = body["messages"]

      stream(conn, message(text_block(0, ~s({"ok": true}))))
    end)

    assert {:ok,
            %{
              data: %{"ok" => true},
              model: "claude-opus-5-5",
              input_tokens: 12,
              output_tokens: 34
            }} =
             Anthropic.structured(@request)
  end

  test "events split across network chunks are reassembled" do
    raw = sse(message(text_block(0, ~s({"steps": [1, 2, 3]}))))
    {a, rest} = String.split_at(raw, 37)
    {b, c} = String.split_at(rest, 211)

    Req.Test.stub(Anthropic, fn conn ->
      conn = Plug.Conn.send_chunked(conn, 200)
      Enum.reduce([a, b, c], conn, fn part, conn -> elem(Plug.Conn.chunk(conn, part), 1) end)
    end)

    assert {:ok, %{data: %{"steps" => [1, 2, 3]}}} = Anthropic.structured(@request)
  end

  for {status, kind} <- [
        {401, :auth},
        {429, :rate_limited},
        {529, :overloaded},
        {500, :server_error},
        {400, :bad_request}
      ] do
    test "maps HTTP #{status} to #{kind}" do
      Req.Test.stub(Anthropic, fn conn ->
        reply(conn, unquote(status), %{"error" => %{"message" => "nope"}})
      end)

      assert {:error, %Error{kind: unquote(kind), message: "HTTP " <> _}} =
               Anthropic.structured(@request)
    end
  end

  test "an error sent mid-stream inside an HTTP 200 is an error, not an empty answer" do
    Req.Test.stub(Anthropic, &stream(&1, overloaded()))

    assert {:error, %Error{kind: :overloaded, message: "overloaded_error: Overloaded"}} =
             Anthropic.structured(@request)
  end

  test "a mid-stream overload is retried like an HTTP 529" do
    config = Application.get_env(:waypoint, Anthropic)

    Application.put_env(
      :waypoint,
      Anthropic,
      Keyword.put(config, :req_options,
        plug: {Req.Test, Anthropic},
        retry_delay: fn _ -> 0 end,
        retry_log_level: false
      )
    )

    on_exit(fn -> Application.put_env(:waypoint, Anthropic, config) end)

    Req.Test.expect(Anthropic, &stream(&1, overloaded()))
    Req.Test.expect(Anthropic, &stream(&1, message(text_block(0, ~s({"ok": 1})))))

    assert {:ok, %{data: %{"ok" => 1}}} = Anthropic.structured(@request)
    Req.Test.verify!(Anthropic)
  end

  test "after a server-side fallback the answer is the text after the hand-over" do
    blocks =
      text_block(0, ~s({"partial":)) ++
        [
          %{
            "type" => "content_block_start",
            "index" => 1,
            "content_block" => %{"type" => "fallback"}
          },
          %{"type" => "content_block_stop", "index" => 1}
        ] ++ text_block(2, ~s({"ok": "fallback model"}))

    Req.Test.stub(Anthropic, &stream(&1, message(blocks)))

    assert {:ok, %{data: %{"ok" => "fallback model"}}} = Anthropic.structured(@request)
  end

  test "a refusal or a truncated answer is an error, not data" do
    Req.Test.stub(Anthropic, &stream(&1, message([], "refusal")))
    assert {:error, %Error{kind: :refused}} = Anthropic.structured(@request)

    Req.Test.stub(Anthropic, &stream(&1, message(text_block(0, ~s({"a":)), "max_tokens")))
    assert {:error, %Error{kind: :truncated}} = Anthropic.structured(@request)
  end

  test "text that is not a JSON object is invalid output" do
    Req.Test.stub(Anthropic, &stream(&1, message(text_block(0, "Sure! Here you go"))))
    assert {:error, %Error{kind: :invalid_output}} = Anthropic.structured(@request)
  end

  test "a stream that stops before it starts is a network error" do
    Req.Test.stub(Anthropic, &stream(&1, [%{"type" => "ping"}]))
    assert {:error, %Error{kind: :network}} = Anthropic.structured(@request)
  end

  test "a connection that goes silent is reported as a timeout" do
    Req.Test.stub(Anthropic, &Req.Test.transport_error(&1, :timeout))
    assert {:error, %Error{kind: :timeout}} = Anthropic.structured(@request)
  end

  test "without an API key it fails fast and says so" do
    config = Application.get_env(:waypoint, Anthropic)
    Application.put_env(:waypoint, Anthropic, Keyword.delete(config, :api_key))
    on_exit(fn -> Application.put_env(:waypoint, Anthropic, config) end)

    refute Anthropic.configured?()
    assert {:error, %Error{kind: :not_configured}} = Anthropic.structured(@request)
  end
end
