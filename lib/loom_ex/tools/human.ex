defmodule LoomEx.Tools.Human do
  @moduledoc """
  Human-in-the-loop tool. Pauses the agent and waits for a human response.

  Requires `ctx[:human_pid]` to be set to a process that handles:
  - Receives: `{:human_request, ref, from_pid, question}`
  - Responds: `send(from_pid, {:human_response, ref, answer})`

  If no human_pid is configured, returns an error.
  """

  use LoomEx.Tool

  @default_timeout_ms 300_000

  @impl true
  def name, do: "human"

  @impl true
  def description do
    "Ask the human user a question and wait for their response. Use when you need clarification, approval, or input."
  end

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        question: %{type: "string", description: "The question to ask the human"}
      },
      required: ["question"]
    }
  end

  @impl true
  def execute(%{"question" => question}, ctx) do
    human_pid = ctx[:human_pid]
    timeout = ctx[:human_timeout_ms] || @default_timeout_ms

    if human_pid && Process.alive?(human_pid) do
      ref = make_ref()
      send(human_pid, {:human_request, ref, self(), question})

      receive do
        {:human_response, ^ref, answer} ->
          {:ok, %{"answer" => answer}}
      after
        timeout ->
          {:error, "Human did not respond within #{div(timeout, 1000)} seconds"}
      end
    else
      {:error,
       "No human handler configured. Set ctx[:human_pid] to a process that handles :human_request messages."}
    end
  end
end
