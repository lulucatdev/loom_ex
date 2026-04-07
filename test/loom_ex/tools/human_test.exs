defmodule LoomEx.Tools.HumanTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tools.Human

  test "sends request and receives response" do
    # Start a handler process that auto-responds
    test_pid = self()

    handler =
      spawn(fn ->
        receive do
          {:human_request, ref, from, question} ->
            send(test_pid, {:got_question, question})
            send(from, {:human_response, ref, "yes, I approve"})
        end
      end)

    {:ok, result} = Human.execute(%{"question" => "Should I proceed?"}, %{human_pid: handler})
    assert result["answer"] == "yes, I approve"

    # Verify the question was received
    assert_receive {:got_question, "Should I proceed?"}
  end

  test "times out when no response" do
    handler =
      spawn(fn ->
        # Never responds
        Process.sleep(:infinity)
      end)

    {:error, msg} =
      Human.execute(
        %{"question" => "Hello?"},
        %{human_pid: handler, human_timeout_ms: 100}
      )

    assert msg =~ "did not respond"
    Process.exit(handler, :kill)
  end

  test "errors when no human_pid configured" do
    {:error, msg} = Human.execute(%{"question" => "Hello?"}, %{})
    assert msg =~ "No human handler configured"
  end

  test "errors when human_pid is dead" do
    dead_pid = spawn(fn -> :ok end)
    # Let it die
    Process.sleep(10)

    {:error, msg} = Human.execute(%{"question" => "Hello?"}, %{human_pid: dead_pid})
    assert msg =~ "No human handler configured"
  end

  test "schema is valid" do
    schema = LoomEx.Tool.to_openai_schema(Human)
    assert schema["function"]["name"] == "human"
    assert schema["function"]["parameters"]["required"] == ["question"]
  end
end
