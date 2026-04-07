defmodule LoomEx.Test.Tools.Calculator do
  use LoomEx.Tool

  @impl true
  def name, do: "calculator"

  @impl true
  def description, do: "Evaluate a math expression and return the result."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        expr: %{type: "string", description: "Math expression to evaluate"}
      },
      required: ["expr"]
    }
  end

  @impl true
  def execute(%{"expr" => expr}, _ctx) do
    # Simple and safe for test purposes
    result =
      case expr do
        "6 * 7" -> 42
        "1+1" -> 2
        "1 + 1" -> 2
        "10 / 0" -> raise "division by zero"
        _ -> 0
      end

    {:ok, %{"result" => result}}
  end
end

defmodule LoomEx.Test.Tools.Echo do
  use LoomEx.Tool

  @impl true
  def name, do: "echo"

  @impl true
  def description, do: "Echo back the given text."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        text: %{type: "string"}
      },
      required: ["text"]
    }
  end

  @impl true
  def execute(%{"text" => text}, _ctx) do
    {:ok, text}
  end
end

defmodule LoomEx.Test.Tools.SlowTool do
  use LoomEx.Tool

  @impl true
  def name, do: "slow"

  @impl true
  def description, do: "A tool that takes a long time."

  @impl true
  def parameters, do: %{type: "object", properties: %{}}

  @impl true
  def execute(_args, _ctx) do
    Process.sleep(60_000)
    {:ok, "done"}
  end
end

defmodule LoomEx.Test.Tools.FailingTool do
  use LoomEx.Tool

  @impl true
  def name, do: "failing"

  @impl true
  def description, do: "A tool that always fails."

  @impl true
  def parameters, do: %{type: "object", properties: %{}}

  @impl true
  def execute(_args, _ctx) do
    {:error, "something went wrong"}
  end
end
