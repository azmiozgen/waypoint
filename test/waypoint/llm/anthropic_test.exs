defmodule Waypoint.LLM.AnthropicTest do
  use ExUnit.Case

  alias Waypoint.LLM.{Anthropic, Error}

  @request %{system: "sys", prompt: "hello", schema: %{"type" => "object"}, max_tokens: 100}

  defp reply(conn, status, body), do: conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)

  defp message(text, stop_reason \\ "end_turn") do
    %{
      "model" => "claude-opus-5-5",
      "stop_reason" => stop_reason,
      "content" => [%{"type" => "text", "text" => text}],
      "usage" => %{"input_tokens" => 12, "output_tokens" => 34}
    }
  end

  test "sends a structured-output request and parses the JSON answer" do
    Req.Test.stub(Anthropic, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      body = JSON.decode!(raw)

      assert Plug.Conn.get_req_header(conn, "x-api-key") == ["test-key"]
      assert Plug.Conn.get_req_header(conn, "anthropic-version") == ["2026-10-21"]

      assert body["output_config"]["format"] == %{
               "type" => "json_schema",
               "schema" => %{"type" => "object"}
             }

      assert body["fallbacks"] == "default"
      assert [%{"role" => "user", "content" => "hello"}] = body["messages"]

      reply(conn, 200, message(~s({"ok": true})))
    end)

    assert {:ok, %{data: %{"ok" => true}, input_tokens: 12, output_tokens: 34}} =
             Anthropic.structured(@request)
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

  test "a refusal or a truncated answer is an error, not data" do
    Req.Test.stub(Anthropic, &reply(&1, 200, message("", "refusal")))
    assert {:error, %Error{kind: :refused}} = Anthropic.structured(@request)

    Req.Test.stub(Anthropic, &reply(&1, 200, message(~s({"a":), "max_tokens")))
    assert {:error, %Error{kind: :truncated}} = Anthropic.structured(@request)
  end

  test "text that is not a JSON object is invalid output" do
    Req.Test.stub(Anthropic, &reply(&1, 200, message("Sure! Here you go")))
    assert {:error, %Error{kind: :invalid_output}} = Anthropic.structured(@request)
  end

  test "a transport timeout is reported as a timeout" do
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
