defmodule LoomEx.Tools.BashTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.Bash

  test "executes a simple command" do
    {:ok, result} = Bash.execute(%{"command" => "echo hello"}, %{})
    assert result["output"] =~ "hello"
    assert result["exit_code"] == 0
  end

  test "returns exit code for failed commands" do
    {:ok, result} = Bash.execute(%{"command" => "exit 42"}, %{})
    assert result["exit_code"] == 42
  end

  test "respects cwd context" do
    {:ok, result} = Bash.execute(%{"command" => "pwd"}, %{cwd: "/tmp"})
    assert String.trim(result["output"]) =~ "/tmp"
  end

  test "times out long commands" do
    {:error, msg} = Bash.execute(%{"command" => "sleep 60", "timeout_ms" => 100}, %{})
    assert msg =~ "timed out"
  end

  test "captures stderr" do
    {:ok, result} = Bash.execute(%{"command" => "echo err >&2"}, %{})
    assert result["output"] =~ "err"
  end

  test "schema is valid" do
    schema = LoomEx.Tool.to_openai_schema(Bash)
    assert schema["function"]["name"] == "bash"
    assert schema["function"]["parameters"]["required"] == ["command"]
  end
end
