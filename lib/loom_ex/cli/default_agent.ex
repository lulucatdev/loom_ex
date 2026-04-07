defmodule LoomEx.CLI.DefaultAgent do
  @moduledoc """
  Dynamically configured agent for CLI usage.
  Model and tools are set via process dictionary before execution.
  """

  use LoomEx.Agent

  @default_model "fireworks/accounts/fireworks/models/kimi-k2p5"

  @tool_map %{
    "bash" => LoomEx.Tools.Bash,
    "read_file" => LoomEx.Tools.ReadFile,
    "write_file" => LoomEx.Tools.WriteFile,
    "edit_file" => LoomEx.Tools.EditFile,
    "grep" => LoomEx.Tools.Grep,
    "glob" => LoomEx.Tools.Glob,
    "human" => LoomEx.Tools.Human
  }

  def tool_map, do: @tool_map

  @impl true
  def system_prompt(_ctx) do
    Process.get(:loom_ex_cli_system_prompt, "You are a helpful AI assistant.")
  end

  @impl true
  def tools do
    Process.get(:loom_ex_cli_tools, [])
  end

  @impl true
  def model do
    Process.get(:loom_ex_cli_model, @default_model)
  end

  @impl true
  def temperature, do: 0.1

  @doc "Configure this agent for CLI usage. Must be called in the same process as LoomEx.run."
  def configure(opts) do
    if model = opts[:model], do: Process.put(:loom_ex_cli_model, model)

    if tool_names = opts[:tools] do
      tool_modules =
        tool_names
        |> Enum.map(&Map.get(@tool_map, &1))
        |> Enum.reject(&is_nil/1)

      Process.put(:loom_ex_cli_tools, tool_modules)
    end

    if prompt = opts[:system_prompt], do: Process.put(:loom_ex_cli_system_prompt, prompt)
  end
end
