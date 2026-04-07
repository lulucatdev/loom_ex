defmodule LoomEx.E2ETest do
  use ExUnit.Case

  @moduletag :e2e

  setup do
    Application.put_env(:loom_ex, :providers, %{
      fireworks: %{
        api_key: System.get_env("FIREWORKS_API_KEY") || "set-FIREWORKS_API_KEY-env",
        base_url: "https://api.fireworks.ai/inference/v1/chat/completions"
      }
    })

    :ok
  end

  defmodule CalcTool do
    use LoomEx.Tool

    @impl true
    def name, do: "calculator"

    @impl true
    def description,
      do: "Evaluate a math expression. Input: expr (string). Returns numeric result."

    @impl true
    def parameters do
      %{
        type: "object",
        properties: %{
          expr: %{type: "string", description: "Math expression, e.g. '6 * 7'"}
        },
        required: ["expr"]
      }
    end

    @impl true
    def execute(%{"expr" => expr}, _ctx) do
      try do
        {result, _} = Code.eval_string(expr)
        {:ok, %{"result" => result}}
      rescue
        e -> {:error, Exception.message(e)}
      end
    end
  end

  defmodule CalcAgent do
    use LoomEx.Agent

    @impl true
    def system_prompt(_ctx) do
      "You are a calculator. When asked a math question, use the calculator tool. Be concise."
    end

    @impl true
    def tools, do: [LoomEx.E2ETest.CalcTool]

    @impl true
    def model, do: "fireworks/accounts/fireworks/models/kimi-k2p5"

    @impl true
    def temperature, do: 0.0
  end

  defmodule SimpleAgent do
    use LoomEx.Agent

    @impl true
    def system_prompt(_ctx), do: "Reply with exactly one word."

    @impl true
    def tools, do: []

    @impl true
    def model, do: "fireworks/accounts/fireworks/models/kimi-k2p5"

    @impl true
    def temperature, do: 0.0
  end

  test "text-only: simple question gets streamed response" do
    ref = make_ref()
    me = self()

    {:ok, result} =
      LoomEx.run(SimpleAgent, [LoomEx.Message.user("Say hello")],
        sink: fn event -> send(me, {ref, event}) end
      )

    assert result.finish_reason == :stop
    assert result.steps == 1

    events = flush_events(ref)
    text_deltas = for {:text_delta, d} <- events, do: d
    full_text = Enum.join(text_deltas)
    assert String.length(full_text) > 0
    IO.puts("\n  [E2E text-only] Response: #{full_text}")

    # Check the last message is an assistant message with content
    last_msg = List.last(result.messages)
    assert last_msg.role == :assistant
    assert last_msg.content != nil and last_msg.content != ""
  end

  test "tool call: calculator agent performs multi-step" do
    ref = make_ref()
    me = self()

    {:ok, result} =
      LoomEx.run(CalcAgent, [LoomEx.Message.user("What is 123 * 456?")],
        sink: fn event -> send(me, {ref, event}) end
      )

    assert result.finish_reason == :stop
    # Should take at least 2 steps: tool call + final text
    assert result.steps >= 2

    events = flush_events(ref)

    # Verify tool was called
    tool_starts = for {:tool_call_start, _, name} <- events, do: name
    assert "calculator" in tool_starts

    # Verify tool completed
    tool_completes = for {:tool_call_complete, tc} <- events, do: tc
    assert length(tool_completes) >= 1
    [first_tc | _] = tool_completes
    assert first_tc.name == "calculator"

    # Verify tool result was emitted
    tool_results = for {:tool_result, _, r} <- events, do: r
    assert length(tool_results) >= 1

    # Verify final text mentions the correct answer (56088)
    text_deltas = for {:text_delta, d} <- events, do: d
    full_text = Enum.join(text_deltas)
    assert full_text =~ "56088" or full_text =~ "56,088"

    IO.puts(
      "\n  [E2E tool call] Steps: #{result.steps}, Response: #{String.slice(full_text, 0, 200)}"
    )

    # Check message history structure
    roles = Enum.map(result.messages, & &1.role)
    assert :system in roles
    assert :user in roles
    assert :tool in roles
    # Should have at least: system, user, assistant(tool_call), tool, assistant(text)
    assert length(roles) >= 5
  end

  defp flush_events(ref) do
    receive do
      {^ref, event} -> [event | flush_events(ref)]
    after
      0 -> []
    end
  end
end
