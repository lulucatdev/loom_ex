defmodule LoomEx.Phoenix.PlugTest do
  use ExUnit.Case

  # Integration test: full agent execution through LoomEx.Phoenix.Plug → SSE output

  defmodule AgentPlug do
    use Plug.Router

    plug(:match)
    plug(Plug.Parsers, parsers: [:json], json_decoder: Jason)
    plug(:dispatch)

    post "/chat" do
      messages = conn.body_params["messages"] || []

      {conn, _result} =
        LoomEx.Phoenix.Plug.stream_agent(
          conn,
          LoomEx.Test.Agents.CalculatorAgent,
          messages
        )

      conn
    end

    post "/chat-simple" do
      messages = conn.body_params["messages"] || []

      {conn, _result} =
        LoomEx.Phoenix.Plug.stream_agent(
          conn,
          LoomEx.Test.Agents.SimpleAgent,
          messages
        )

      conn
    end

    match _ do
      send_resp(conn, 404, "not found")
    end
  end

  setup do
    # Start fake LLM server
    {:ok, llm_pid, llm_port} = LoomEx.Test.FakeLLMServer.start(:text_only)

    Application.put_env(:loom_ex, :providers, %{
      test: %{
        api_key: "test-key",
        base_url: "http://127.0.0.1:#{llm_port}/v1/chat/completions"
      }
    })

    # Start the agent plug
    {:ok, plug_pid} = Bandit.start_link(plug: AgentPlug, port: 0, ip: :loopback)
    {:ok, {_ip, plug_port}} = ThousandIsland.listener_info(plug_pid)

    on_exit(fn ->
      try do
        Supervisor.stop(llm_pid, :normal)
      catch
        :exit, _ -> :ok
      end

      try do
        Supervisor.stop(plug_pid, :normal)
      catch
        :exit, _ -> :ok
      end
    end)

    %{plug_url: "http://127.0.0.1:#{plug_port}"}
  end

  defp parse_sse(body) do
    body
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

  test "text-only agent streams valid AI SDK v2 SSE", %{plug_url: url} do
    Application.put_env(:loom_ex, :test_scenario, :text_only)

    resp =
      Req.post!(
        url: "#{url}/chat-simple",
        json: %{"messages" => [%{"role" => "user", "content" => "hi"}]}
      )

    assert resp.status == 200
    events = parse_sse(resp.body)

    types =
      Enum.map(events, fn
        :done -> "done"
        e -> e["type"]
      end)

    # Should have full AI SDK v2 event sequence
    assert "start" in types
    assert "text-start" in types
    assert "text-delta" in types
    assert "text-end" in types
    assert "finish" in types

    assert :done in Enum.map(events, fn
             :done -> :done
             _ -> nil
           end)

    # Text content
    deltas = events |> Enum.filter(&match?(%{"type" => "text-delta"}, &1))
    text = Enum.map_join(deltas, & &1["delta"])
    assert text == "Hello world!"
  end

  test "tool-calling agent streams tool events then text", %{plug_url: url} do
    Application.put_env(:loom_ex, :test_scenario, :tool_then_text)

    resp =
      Req.post!(
        url: "#{url}/chat",
        json: %{"messages" => [%{"role" => "user", "content" => "What is 6 * 7?"}]}
      )

    assert resp.status == 200
    events = parse_sse(resp.body)

    types =
      Enum.map(events, fn
        :done -> "done"
        e -> e["type"]
      end)

    # Should have tool events
    assert "tool-input-start" in types
    assert "tool-input-available" in types
    assert "finish-step" in types

    # Should have continuation text
    assert "start-step" in types

    # Tool details
    ti = Enum.find(events, &match?(%{"type" => "tool-input-available"}, &1))
    assert ti["toolName"] == "calculator"
    assert ti["input"]["expr"] == "6 * 7"

    # Final text
    deltas = events |> Enum.filter(&match?(%{"type" => "text-delta"}, &1))
    text = Enum.map_join(deltas, & &1["delta"])
    assert text =~ "42"
  end
end
