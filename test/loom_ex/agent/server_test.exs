defmodule LoomEx.Agent.ServerTest do
  use ExUnit.Case

  alias LoomEx.Message

  setup do
    {:ok, pid, port} = LoomEx.Test.FakeLLMServer.start(:text_only)

    Application.put_env(:loom_ex, :providers, %{
      test: %{
        api_key: "test-key",
        base_url: "http://127.0.0.1:#{port}/v1/chat/completions"
      }
    })

    on_exit(fn ->
      try do
        LoomEx.Test.FakeLLMServer.stop(pid)
      catch
        :exit, _ -> :ok
      end
    end)

    :ok
  end

  test "start_agent and single call" do
    Application.put_env(:loom_ex, :test_scenario, :text_only)

    {:ok, pid} = LoomEx.start_agent(LoomEx.Test.Agents.SimpleAgent)
    {:ok, result} = LoomEx.call(pid, "Hello")

    assert result.finish_reason == :stop
    assert result.steps == 1

    # Messages should include system + user + assistant
    messages = LoomEx.get_messages(pid)
    roles = Enum.map(messages, & &1.role)
    assert roles == [:system, :user, :assistant]
  end

  test "multi-turn conversation accumulates messages" do
    Application.put_env(:loom_ex, :test_scenario, :text_only)

    {:ok, pid} = LoomEx.start_agent(LoomEx.Test.Agents.SimpleAgent)

    {:ok, _} = LoomEx.call(pid, "First message")
    {:ok, _} = LoomEx.call(pid, "Second message")

    messages = LoomEx.get_messages(pid)
    roles = Enum.map(messages, & &1.role)
    # system, user1, assistant1, user2, assistant2
    assert roles == [:system, :user, :assistant, :user, :assistant]
  end

  test "tool-calling conversation preserves tool messages" do
    Application.put_env(:loom_ex, :test_scenario, :tool_then_text)

    {:ok, pid} = LoomEx.start_agent(LoomEx.Test.Agents.CalculatorAgent)
    {:ok, result} = LoomEx.call(pid, "What is 6 * 7?")

    assert result.steps == 2

    messages = LoomEx.get_messages(pid)
    roles = Enum.map(messages, & &1.role)
    # system, user, assistant(tool_call), tool, assistant(text)
    assert roles == [:system, :user, :assistant, :tool, :assistant]
  end

  test "call with sink receives events" do
    Application.put_env(:loom_ex, :test_scenario, :text_only)

    {:ok, pid} = LoomEx.start_agent(LoomEx.Test.Agents.SimpleAgent)

    ref = make_ref()
    me = self()

    {:ok, _} = LoomEx.call(pid, "Hello", sink: fn event -> send(me, {ref, event}) end)

    events = flush(ref)
    text_deltas = for {:text_delta, d} <- events, do: d
    assert Enum.join(text_deltas) == "Hello world!"
  end

  defp flush(ref) do
    receive do
      {^ref, event} -> [event | flush(ref)]
    after
      0 -> []
    end
  end
end
