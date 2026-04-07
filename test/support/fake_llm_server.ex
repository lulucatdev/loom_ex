defmodule LoomEx.Test.FakeLLMServer do
  @moduledoc """
  Fake OpenAI-compatible SSE server for integration testing.
  Start with `start/1` passing a scenario, then configure LoomEx providers to point at it.
  """

  use Plug.Router

  plug(:match)
  plug(Plug.Parsers, parsers: [:json], json_decoder: Jason)
  plug(:dispatch)

  post "/v1/chat/completions" do
    scenario = Application.get_env(:loom_ex, :test_scenario, :text_only)
    conn = put_resp_content_type(conn, "text/event-stream")
    conn = send_chunked(conn, 200)

    events = build_events(scenario, conn.body_params)

    Enum.each(events, fn event ->
      chunk(conn, "data: #{Jason.encode!(event)}\n\n")
    end)

    chunk(conn, "data: [DONE]\n\n")
    conn
  end

  match _ do
    send_resp(conn, 404, "not found")
  end

  def start(scenario \\ :text_only) do
    Application.put_env(:loom_ex, :test_scenario, scenario)
    {:ok, pid} = Bandit.start_link(plug: __MODULE__, port: 0, ip: :loopback)
    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    {:ok, pid, port}
  end

  def stop(pid) do
    Supervisor.stop(pid, :normal)
  catch
    :exit, _ -> :ok
  end

  defp build_events(:text_only, _params) do
    # Simple text response in 3 chunks
    [
      sse_delta(%{"content" => "Hello"}),
      sse_delta(%{"content" => " world"}),
      sse_delta(%{"content" => "!"}, "stop")
    ]
  end

  defp build_events(:single_tool_call, _params) do
    # LLM calls a tool
    [
      sse_delta(%{
        "tool_calls" => [
          %{
            "index" => 0,
            "id" => "call_001",
            "function" => %{"name" => "calculator", "arguments" => ""}
          }
        ]
      }),
      sse_delta(%{
        "tool_calls" => [
          %{
            "index" => 0,
            "function" => %{"arguments" => "{\"expr\":"}
          }
        ]
      }),
      sse_delta(
        %{
          "tool_calls" => [
            %{
              "index" => 0,
              "function" => %{"arguments" => "\"6 * 7\"}"}
            }
          ]
        },
        "tool_calls"
      )
    ]
  end

  defp build_events(:tool_then_text, params) do
    # Check if this is a continuation (tool results present)
    messages = params["messages"] || []
    has_tool_result = Enum.any?(messages, fn m -> m["role"] == "tool" end)

    if has_tool_result do
      # Second call: return text based on tool result
      [
        sse_delta(%{"content" => "The answer is 42."}),
        sse_delta(%{}, "stop")
      ]
    else
      # First call: request tool
      build_events(:single_tool_call, params)
    end
  end

  defp build_events(:multi_tool_call, params) do
    messages = params["messages"] || []
    has_tool_result = Enum.any?(messages, fn m -> m["role"] == "tool" end)

    if has_tool_result do
      [
        sse_delta(%{"content" => "Done: 2 and hi."}),
        sse_delta(%{}, "stop")
      ]
    else
      # Two tools called in parallel
      [
        sse_delta(%{
          "tool_calls" => [
            %{
              "index" => 0,
              "id" => "call_001",
              "function" => %{"name" => "calculator", "arguments" => ""}
            },
            %{
              "index" => 1,
              "id" => "call_002",
              "function" => %{"name" => "echo", "arguments" => ""}
            }
          ]
        }),
        sse_delta(
          %{
            "tool_calls" => [
              %{"index" => 0, "function" => %{"arguments" => "{\"expr\":\"1+1\"}"}},
              %{"index" => 1, "function" => %{"arguments" => "{\"text\":\"hi\"}"}}
            ]
          },
          "tool_calls"
        )
      ]
    end
  end

  defp build_events(:reasoning, _params) do
    [
      sse_delta(%{"reasoning_content" => "Let me think..."}),
      sse_delta(%{"reasoning_content" => " The answer is clear."}),
      sse_delta(%{"content" => "42"}),
      sse_delta(%{}, "stop")
    ]
  end

  defp build_events(:error_response, _params) do
    # Simulates an error in the response
    [
      sse_delta(%{"content" => "partial"})
      # The server just stops here without a finish_reason
    ]
  end

  defp sse_delta(delta, finish_reason \\ nil) do
    choice = %{"index" => 0, "delta" => delta}
    choice = if finish_reason, do: Map.put(choice, "finish_reason", finish_reason), else: choice
    %{"choices" => [choice]}
  end
end
