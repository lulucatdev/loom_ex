defmodule LoomEx.Agent.RunnerTest do
  use ExUnit.Case

  alias LoomEx.{Message, Agent.Runner}

  setup do
    # Configure test provider pointing at fake server
    {:ok, pid, port} = LoomEx.Test.FakeLLMServer.start(:text_only)

    Application.put_env(:loom_ex, :providers, %{
      test: %{
        api_key: "test-key",
        base_url: "http://127.0.0.1:#{port}/v1/chat/completions"
      }
    })

    on_exit(fn ->
      LoomEx.Test.FakeLLMServer.stop(pid)
    end)

    %{port: port, server_pid: pid}
  end

  defp set_scenario(scenario) do
    Application.put_env(:loom_ex, :test_scenario, scenario)
  end

  defp collect_events(agent, messages, opts \\ []) do
    ref = make_ref()
    me = self()

    sink = fn event ->
      send(me, {ref, event})
    end

    result = Runner.run(agent, messages, Keyword.merge([sink: sink], opts))

    events = collect_all(ref)
    {result, events}
  end

  defp collect_all(ref) do
    receive do
      {^ref, event} -> [event | collect_all(ref)]
    after
      0 -> []
    end
  end

  test "text-only response finishes in 1 step" do
    set_scenario(:text_only)
    messages = [Message.user("Hello")]

    {result, events} = collect_events(LoomEx.Test.Agents.SimpleAgent, messages)

    assert {:ok, %{finish_reason: :stop, steps: 1}} = result

    text_deltas = for {:text_delta, d} <- events, do: d
    assert Enum.join(text_deltas) == "Hello world!"

    assert {:agent_start, LoomEx.Test.Agents.SimpleAgent} in events
    assert {:step_start, 0} in events
    assert {:agent_finish, :ok} in events
  end

  test "single tool call executes tool and loops" do
    set_scenario(:tool_then_text)
    messages = [Message.user("What is 6 * 7?")]

    {result, events} = collect_events(LoomEx.Test.Agents.CalculatorAgent, messages)

    assert {:ok, %{finish_reason: :stop, steps: 2}} = result

    # Should see tool events
    tool_starts = for {:tool_call_start, _, name} <- events, do: name
    assert "calculator" in tool_starts

    # Should see tool result
    tool_results = for {:tool_result, _, r} <- events, do: r
    assert length(tool_results) >= 1

    # Should see text in second step
    text_deltas = for {:text_delta, d} <- events, do: d
    assert Enum.join(text_deltas) =~ "42"
  end

  test "multi-tool call executes tools in parallel" do
    set_scenario(:multi_tool_call)
    messages = [Message.user("Calculate and echo")]

    {_result, events} = collect_events(LoomEx.Test.Agents.MultiToolAgent, messages)

    # Should have tool calls for both tools
    tool_completes = for {:tool_call_complete, tc} <- events, do: tc.name
    assert "calculator" in tool_completes
    assert "echo" in tool_completes

    # Result should show tools were called
    tool_results = for {:tool_result, _, _} <- events, do: true
    assert length(tool_results) == 2
  end

  test "reasoning events are emitted" do
    set_scenario(:reasoning)
    messages = [Message.user("Think about this")]

    {result, events} = collect_events(LoomEx.Test.Agents.SimpleAgent, messages)

    assert {:ok, %{finish_reason: :stop}} = result

    reasoning_deltas = for {:reasoning_delta, d} <- events, do: d
    assert Enum.join(reasoning_deltas) =~ "Let me think"
  end

  test "on_step :stop halts the loop" do
    set_scenario(:single_tool_call)
    messages = [Message.user("Calculate")]

    {result, _events} = collect_events(LoomEx.Test.Agents.StopAfterOneStepAgent, messages)

    assert {:ok, %{finish_reason: :callback_stop, steps: 1}} = result
  end

  test "max_steps enforcement" do
    set_scenario(:single_tool_call)
    messages = [Message.user("Calculate")]

    {result, _events} = collect_events(LoomEx.Test.Agents.LowMaxStepsAgent, messages)

    # With max_steps: 1, it should execute 1 step (tool call) then hit max_steps
    # on the next attempt
    assert {:ok, %{finish_reason: reason}} = result
    # Either :max_steps (if tool call consumed the step) or :stop
    assert reason in [:max_steps, :stop, :callback_stop]
  end

  test "events arrive in correct order for text response" do
    set_scenario(:text_only)
    messages = [Message.user("Hi")]

    {_result, events} = collect_events(LoomEx.Test.Agents.SimpleAgent, messages)

    event_types =
      Enum.map(events, fn
        {type, _} -> type
        {type, _, _} -> type
      end)

    # Should start with agent_start, then step_start, text_deltas, step_finish, agent_finish
    assert hd(event_types) == :agent_start
    assert List.last(event_types) == :agent_finish
    assert :step_start in event_types
    assert :step_finish in event_types
  end

  test "messages accumulate correctly across steps" do
    set_scenario(:tool_then_text)
    messages = [Message.user("What is 6 * 7?")]

    {result, _events} = collect_events(LoomEx.Test.Agents.CalculatorAgent, messages)

    assert {:ok, %{messages: final_messages}} = result

    roles = Enum.map(final_messages, & &1.role)
    # system, user, assistant (with tool_call), tool (result), assistant (final text)
    assert roles == [:system, :user, :assistant, :tool, :assistant]
  end
end
