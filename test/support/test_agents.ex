defmodule LoomEx.Test.Agents.SimpleAgent do
  use LoomEx.Agent

  @impl true
  def system_prompt(_ctx), do: "You are a test agent."

  @impl true
  def tools, do: []

  @impl true
  def model, do: "test/test-model"
end

defmodule LoomEx.Test.Agents.CalculatorAgent do
  use LoomEx.Agent

  @impl true
  def system_prompt(_ctx), do: "You are a calculator. Use the calculator tool."

  @impl true
  def tools, do: [LoomEx.Test.Tools.Calculator]

  @impl true
  def model, do: "test/test-model"
end

defmodule LoomEx.Test.Agents.MultiToolAgent do
  use LoomEx.Agent

  @impl true
  def system_prompt(_ctx), do: "You have multiple tools."

  @impl true
  def tools, do: [LoomEx.Test.Tools.Calculator, LoomEx.Test.Tools.Echo]

  @impl true
  def model, do: "test/test-model"
end

defmodule LoomEx.Test.Agents.StopAfterOneStepAgent do
  use LoomEx.Agent

  @impl true
  def system_prompt(_ctx), do: "Test agent that stops after one step."

  @impl true
  def tools, do: [LoomEx.Test.Tools.Calculator]

  @impl true
  def model, do: "test/test-model"

  @impl true
  def max_steps, do: 1

  @impl true
  def on_step(_info, _ctx), do: :stop
end

defmodule LoomEx.Test.Agents.LowMaxStepsAgent do
  use LoomEx.Agent

  @impl true
  def system_prompt(_ctx), do: "Test agent with low max steps."

  @impl true
  def tools, do: [LoomEx.Test.Tools.Calculator]

  @impl true
  def model, do: "test/test-model"

  @impl true
  def max_steps, do: 1
end
