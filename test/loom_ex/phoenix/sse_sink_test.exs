defmodule LoomEx.Phoenix.SSESinkTest do
  use ExUnit.Case

  # Test SSE sink through a real HTTP server (Bandit) to capture chunked output

  defmodule TestPlug do
    use Plug.Router

    plug(:match)
    plug(Plug.Parsers, parsers: [:json], json_decoder: Jason)
    plug(:dispatch)

    post "/text-only" do
      s = LoomEx.Phoenix.SSESink.init(conn)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_start, TestAgent}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_start, 0}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:text_delta, "Hello"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:text_delta, " world"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_finish, 0, "stop"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_finish, :ok}, s)
      s.conn
    end

    post "/reasoning" do
      s = LoomEx.Phoenix.SSESink.init(conn)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_start, TestAgent}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_start, 0}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:reasoning_delta, "thinking..."}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:reasoning_delta, " more"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:text_delta, "answer"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_finish, 0, "stop"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_finish, :ok}, s)
      s.conn
    end

    post "/tool-call" do
      tc = %LoomEx.ToolCall{id: "call_001", name: "calc", arguments: %{"expr" => "1+1"}}
      s = LoomEx.Phoenix.SSESink.init(conn)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_start, TestAgent}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_start, 0}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:tool_call_complete, tc}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_finish, 0, "tool_calls"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_finish, :ok}, s)
      s.conn
    end

    post "/continuation" do
      s = LoomEx.Phoenix.SSESink.init(conn)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_start, TestAgent}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_start, 1}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:text_delta, "continued"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:step_finish, 1, "stop"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_finish, :ok}, s)
      s.conn
    end

    post "/error" do
      s = LoomEx.Phoenix.SSESink.init(conn)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:error, "something broke"}, s)
      {:ok, s} = LoomEx.Phoenix.SSESink.emit({:agent_finish, :ok}, s)
      s.conn
    end

    match _ do
      send_resp(conn, 404, "not found")
    end
  end

  setup_all do
    {:ok, pid} = Bandit.start_link(plug: TestPlug, port: 0, ip: :loopback)
    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    %{base_url: "http://127.0.0.1:#{port}"}
  end

  defp fetch_events(base_url, path) do
    resp = Req.post!(url: "#{base_url}#{path}", json: %{})

    resp.body
    |> String.split("data: ")
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(fn chunk ->
      chunk = String.trim_trailing(chunk)

      case chunk do
        "[DONE]" -> :done
        json -> Jason.decode!(json)
      end
    end)
  end

  test "text streaming produces correct AI SDK v2 sequence", %{base_url: url} do
    events = fetch_events(url, "/text-only")

    types =
      Enum.map(events, fn
        :done -> "done"
        e -> e["type"]
      end)

    assert types == [
             "start",
             "text-start",
             "text-delta",
             "text-delta",
             "text-end",
             "finish",
             "done"
           ]

    # Check start has messageId
    start = Enum.at(events, 0)
    assert is_binary(start["messageId"])
    assert String.length(start["messageId"]) == 16

    # Check text deltas
    deltas = events |> Enum.filter(&match?(%{"type" => "text-delta"}, &1))
    assert Enum.map(deltas, & &1["delta"]) == ["Hello", " world"]

    # Check finish
    finish = Enum.find(events, &match?(%{"type" => "finish"}, &1))
    assert finish["finishReason"] == "stop"

    # Check message_id consistency
    msg_id = start["messageId"]
    assert Enum.find(events, &match?(%{"type" => "text-start"}, &1))["id"] == msg_id
    assert Enum.at(deltas, 0)["id"] == msg_id
    assert Enum.find(events, &match?(%{"type" => "text-end"}, &1))["id"] == msg_id
  end

  test "reasoning block open and close", %{base_url: url} do
    events = fetch_events(url, "/reasoning")

    types =
      Enum.map(events, fn
        :done -> "done"
        e -> e["type"]
      end)

    assert types == [
             "start",
             "text-start",
             "reasoning-start",
             "reasoning-delta",
             "reasoning-delta",
             "reasoning-end",
             "text-delta",
             "text-end",
             "finish",
             "done"
           ]

    # Reasoning IDs consistent
    r_start = Enum.find(events, &match?(%{"type" => "reasoning-start"}, &1))
    r_end = Enum.find(events, &match?(%{"type" => "reasoning-end"}, &1))
    r_deltas = Enum.filter(events, &match?(%{"type" => "reasoning-delta"}, &1))

    assert r_start["id"] == r_end["id"]
    assert Enum.all?(r_deltas, &(&1["id"] == r_start["id"]))
    assert String.starts_with?(r_start["id"], "reasoning-")

    # Reasoning content
    assert Enum.map(r_deltas, & &1["delta"]) == ["thinking...", " more"]
  end

  test "tool call emits tool-input events and finish-step", %{base_url: url} do
    events = fetch_events(url, "/tool-call")

    types =
      Enum.map(events, fn
        :done -> "done"
        e -> e["type"]
      end)

    assert "tool-input-start" in types
    assert "tool-input-available" in types
    assert "finish-step" in types
    refute "finish" in types

    ti_start = Enum.find(events, &match?(%{"type" => "tool-input-start"}, &1))
    assert ti_start["toolCallId"] == "call_001"
    assert ti_start["toolName"] == "calc"

    ti_avail = Enum.find(events, &match?(%{"type" => "tool-input-available"}, &1))
    assert ti_avail["toolCallId"] == "call_001"
    assert ti_avail["toolName"] == "calc"
    assert ti_avail["input"] == %{"expr" => "1+1"}
  end

  test "continuation step emits start-step", %{base_url: url} do
    events = fetch_events(url, "/continuation")

    types =
      Enum.map(events, fn
        :done -> "done"
        e -> e["type"]
      end)

    # step_start(1) should produce start-step then text-start
    assert Enum.at(types, 1) == "start-step"
    assert Enum.at(types, 2) == "text-start"
  end

  test "error event", %{base_url: url} do
    events = fetch_events(url, "/error")
    error = Enum.find(events, &match?(%{"type" => "error"}, &1))
    assert error["errorText"] == "something broke"
  end

  test "response has correct SSE headers", %{base_url: url} do
    resp = Req.post!(url: "#{url}/text-only", json: %{})
    headers = Map.new(resp.headers)

    ct = Enum.join(headers["content-type"] || [], "")
    assert ct =~ "text/event-stream"
    assert "v1" in (headers["x-vercel-ai-ui-message-stream"] || [])
  end
end
