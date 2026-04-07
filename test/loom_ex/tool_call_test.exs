defmodule LoomEx.ToolCallTest do
  use ExUnit.Case, async: true

  alias LoomEx.ToolCall

  test "accumulates single tool call in one chunk" do
    pending = ToolCall.new_pending()

    deltas = [
      %{
        "index" => 0,
        "id" => "call_1",
        "function" => %{"name" => "calc", "arguments" => "{\"expr\":\"1+1\"}"}
      }
    ]

    pending = ToolCall.accumulate(pending, deltas)
    [tc] = ToolCall.finalize(pending)

    assert tc.id == "call_1"
    assert tc.name == "calc"
    assert tc.arguments == %{"expr" => "1+1"}
  end

  test "accumulates fragmented arguments" do
    pending = ToolCall.new_pending()

    pending =
      ToolCall.accumulate(pending, [
        %{"index" => 0, "id" => "call_1", "function" => %{"name" => "calc", "arguments" => ""}}
      ])

    pending =
      ToolCall.accumulate(pending, [
        %{"index" => 0, "function" => %{"arguments" => "{\"expr\":"}}
      ])

    pending =
      ToolCall.accumulate(pending, [
        %{"index" => 0, "function" => %{"arguments" => "\"6 * 7\"}"}}
      ])

    [tc] = ToolCall.finalize(pending)
    assert tc.id == "call_1"
    assert tc.name == "calc"
    assert tc.arguments == %{"expr" => "6 * 7"}
  end

  test "accumulates multiple parallel tool calls" do
    pending = ToolCall.new_pending()

    pending =
      ToolCall.accumulate(pending, [
        %{
          "index" => 0,
          "id" => "call_1",
          "function" => %{"name" => "calc", "arguments" => "{\"expr\":\"1+1\"}"}
        },
        %{
          "index" => 1,
          "id" => "call_2",
          "function" => %{"name" => "echo", "arguments" => "{\"text\":\"hi\"}"}
        }
      ])

    tool_calls = ToolCall.finalize(pending)
    assert length(tool_calls) == 2
    assert Enum.at(tool_calls, 0).name == "calc"
    assert Enum.at(tool_calls, 1).name == "echo"
  end

  test "finalize handles malformed JSON" do
    pending = %{0 => %{id: "call_1", name: "test", arguments: "not-json"}}
    [tc] = ToolCall.finalize(pending)
    assert tc.arguments == %{}
  end

  test "new_pending returns empty map" do
    assert ToolCall.new_pending() == %{}
  end
end
