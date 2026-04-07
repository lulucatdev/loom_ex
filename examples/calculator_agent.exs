# Example: Calculator Agent
#
# Run with:
#   mix run examples/calculator_agent.exs
#
# Before running, configure a provider in config/runtime.exs:
#
#   config :loom_ex,
#     providers: %{
#       fireworks: %{
#         api_key: System.get_env("FIREWORKS_API_KEY"),
#         base_url: "https://api.fireworks.ai/inference/v1/chat/completions"
#       }
#     }

defmodule Examples.Tools.Calculator do
  use LoomEx.Tool

  @impl true
  def name, do: "calculator"

  @impl true
  def description, do: "Evaluate a math expression. Returns the numeric result."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        expr: %{type: "string", description: "A math expression to evaluate, e.g. '6 * 7'"}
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

defmodule Examples.CalculatorAgent do
  use LoomEx.Agent

  @impl true
  def system_prompt(_ctx) do
    """
    You are a calculator assistant. When the user asks a math question,
    use the calculator tool to compute the answer. Report the result clearly.
    """
  end

  @impl true
  def tools, do: [Examples.Tools.Calculator]

  @impl true
  def model, do: "fireworks/accounts/fireworks/models/llama4-maverick-instruct-basic"
end

# --- Run ---

IO.puts("=== LoomEx Calculator Agent ===\n")

messages = [LoomEx.Message.user("What is 123 * 456 + 789?")]

IO.write("Agent: ")

{:ok, result} =
  LoomEx.run(Examples.CalculatorAgent, messages,
    sink: fn
      {:text_delta, delta} -> IO.write(delta)
      {:tool_call_complete, tc} -> IO.puts("\n  [Tool: #{tc.name}(#{inspect(tc.arguments)})]")
      {:tool_result, _id, r} -> IO.puts("  [Result: #{inspect(r)}]")
      {:step_start, step} -> if step > 0, do: IO.write("\nAgent: ")
      _ -> :ok
    end
  )

IO.puts("\n\n--- Done in #{result.steps} step(s), finish: #{result.finish_reason} ---")
