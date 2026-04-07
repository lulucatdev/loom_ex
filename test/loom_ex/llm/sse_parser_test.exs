defmodule LoomEx.LLM.SSEParserTest do
  use ExUnit.Case, async: true

  alias LoomEx.LLM.SSEParser

  test "parses complete event in single chunk" do
    buffer = SSEParser.new()
    chunk = ~s|data: {"choices":[{"delta":{"content":"hi"}}]}\n\n|
    {remaining, events} = SSEParser.parse(buffer, chunk)

    assert remaining == ""
    assert [%{"choices" => [%{"delta" => %{"content" => "hi"}}]}] = events
  end

  test "accumulates partial chunks" do
    buffer = SSEParser.new()
    {buffer, events1} = SSEParser.parse(buffer, ~s|data: {"cho|)
    assert events1 == []

    {remaining, events2} = SSEParser.parse(buffer, ~s|ices":[{"delta":{"content":"hi"}}]}\n\n|)
    assert remaining == ""
    assert [%{"choices" => _}] = events2
  end

  test "parses multiple events in single chunk" do
    buffer = SSEParser.new()
    chunk = ~s|data: {"id":"1"}\n\ndata: {"id":"2"}\n\n|
    {remaining, events} = SSEParser.parse(buffer, chunk)

    assert remaining == ""
    assert length(events) == 2
    assert [%{"id" => "1"}, %{"id" => "2"}] = events
  end

  test "silently consumes [DONE]" do
    buffer = SSEParser.new()
    chunk = ~s|data: {"id":"1"}\n\ndata: [DONE]\n\n|
    {_remaining, events} = SSEParser.parse(buffer, chunk)

    assert length(events) == 1
    assert [%{"id" => "1"}] = events
  end

  test "drops malformed JSON" do
    buffer = SSEParser.new()
    chunk = ~s|data: not-json\n\n|
    {_remaining, events} = SSEParser.parse(buffer, chunk)
    assert events == []
  end

  test "ignores non-data lines" do
    buffer = SSEParser.new()
    chunk = ~s|event: message\ndata: {"ok":true}\n\n|
    {_remaining, events} = SSEParser.parse(buffer, chunk)
    assert [%{"ok" => true}] = events
  end

  test "handles empty chunk" do
    buffer = SSEParser.new()
    {remaining, events} = SSEParser.parse(buffer, "")
    assert remaining == ""
    assert events == []
  end
end
