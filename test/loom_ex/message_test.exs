defmodule LoomEx.MessageTest do
  use ExUnit.Case, async: true

  alias LoomEx.Message

  test "system message round-trip" do
    msg = Message.system("You are helpful.")
    wire = Message.to_openai(msg)
    assert wire == %{"role" => "system", "content" => "You are helpful."}
    assert Message.from_openai(wire).role == :system
    assert Message.from_openai(wire).content == "You are helpful."
  end

  test "user message round-trip" do
    msg = Message.user("Hello")
    wire = Message.to_openai(msg)
    assert wire == %{"role" => "user", "content" => "Hello"}
    assert Message.from_openai(wire).role == :user
  end

  test "assistant message with tool_calls" do
    tc = %LoomEx.ToolCall{id: "call_1", name: "calc", arguments: %{"expr" => "1+1"}}
    msg = Message.assistant("Let me calculate.", [tc])
    wire = Message.to_openai(msg)

    assert wire["role"] == "assistant"
    assert wire["content"] == "Let me calculate."
    assert [tool_call] = wire["tool_calls"]
    assert tool_call["id"] == "call_1"
    assert tool_call["function"]["name"] == "calc"
    assert tool_call["function"]["arguments"] == ~s|{"expr":"1+1"}|
  end

  test "assistant message without tool_calls" do
    msg = Message.assistant("Just text.")
    wire = Message.to_openai(msg)
    assert wire["role"] == "assistant"
    refute Map.has_key?(wire, "tool_calls")
  end

  test "tool result message" do
    msg = Message.tool_result("call_1", %{"answer" => 42})
    wire = Message.to_openai(msg)
    assert wire["role"] == "tool"
    assert wire["tool_call_id"] == "call_1"
    assert Jason.decode!(wire["content"]) == %{"answer" => 42}
  end

  test "tool result with string value" do
    msg = Message.tool_result("call_1", "plain text result")
    wire = Message.to_openai(msg)
    assert wire["content"] == "plain text result"
  end

  test "assistant with reasoning_content" do
    msg = %Message{role: :assistant, content: "42", reasoning_content: "thinking..."}
    wire = Message.to_openai(msg)
    assert wire["reasoning_content"] == "thinking..."
  end
end
