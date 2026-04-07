defmodule LoomEx.ContextTest do
  use ExUnit.Case, async: true

  alias LoomEx.{Context, Message}

  test "no compaction when under threshold" do
    messages = [
      Message.system("short"),
      Message.user("hi"),
      Message.assistant("hello")
    ]

    {result, compacted} = Context.maybe_compact(messages, context_window: 128_000)
    refute compacted
    assert result == messages
  end

  test "compacts when over threshold" do
    # Create messages that exceed the threshold
    # With context_window: 100, compact_ratio: 0.6, threshold = 60 tokens
    # bytes_per_token: 4, so threshold = 240 bytes of content
    long_text = String.duplicate("x", 400)

    messages = [
      Message.system("system prompt"),
      Message.user("first user message"),
      Message.assistant(long_text),
      Message.user("second"),
      Message.assistant("more text here"),
      Message.user("third"),
      Message.assistant("latest response")
    ]

    {result, compacted} = Context.maybe_compact(messages, context_window: 100, compact_ratio: 0.6)
    assert compacted

    # First message should be preserved
    assert hd(result).role == :system

    # Second message should be the placeholder
    assert Enum.at(result, 1).content =~ "Earlier conversation omitted"

    # Should have fewer messages than original
    assert length(result) < length(messages)
  end

  test "preserves tool call/result pairs" do
    tc = %LoomEx.ToolCall{id: "call_1", name: "calc", arguments: %{"expr" => "1+1"}}
    long = String.duplicate("x", 500)

    messages = [
      Message.system("sys"),
      Message.user("first"),
      Message.assistant(long),
      Message.user("second"),
      Message.assistant("text", [tc]),
      Message.tool_result("call_1", "2"),
      Message.user("third"),
      Message.assistant("latest")
    ]

    {result, compacted} = Context.maybe_compact(messages, context_window: 100, compact_ratio: 0.6)

    if compacted do
      # If tool_result is kept, its assistant with tool_calls should also be kept
      roles = Enum.map(result, & &1.role)
      tool_idx = Enum.find_index(roles, &(&1 == :tool))

      if tool_idx do
        # Previous message should be assistant with tool_calls
        prev = Enum.at(result, tool_idx - 1)
        assert prev.role == :assistant
        assert prev.tool_calls != nil
      end
    end
  end

  test "handles very few messages gracefully" do
    messages = [Message.system("sys"), Message.user("hi")]
    {result, _compacted} = Context.maybe_compact(messages, context_window: 1)
    # With only 2 messages, compaction returns them as-is (count <= 2 guard)
    assert length(result) == 2
  end

  test "estimate_tokens returns reasonable values" do
    messages = [
      # ~11 bytes
      Message.system("hello world"),
      # ~4 bytes
      Message.user("test")
    ]

    tokens = Context.estimate_tokens(messages)
    # With default 4 bytes/token, should be > 0
    assert tokens > 0
  end
end
