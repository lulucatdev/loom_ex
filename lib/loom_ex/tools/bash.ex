defmodule LoomEx.Tools.Bash do
  use LoomEx.Tool

  @max_output_bytes 102_400

  @impl true
  def name, do: "bash"

  @impl true
  def description, do: "Execute a shell command and return its output."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        command: %{type: "string", description: "The shell command to execute"},
        timeout_ms: %{type: "integer", description: "Timeout in milliseconds (default: 30000)"}
      },
      required: ["command"]
    }
  end

  @impl true
  def execute(%{"command" => command} = args, ctx) do
    timeout = args["timeout_ms"] || 30_000
    opts = [stderr_to_stdout: true]
    opts = if ctx[:cwd], do: [{:cd, ctx[:cwd]} | opts], else: opts

    task =
      Task.async(fn ->
        try do
          {output, exit_code} = System.cmd("sh", ["-c", command], opts)
          {output, exit_code}
        rescue
          e -> {:error, Exception.message(e)}
        end
      end)

    case Task.yield(task, timeout) || Task.shutdown(task) do
      {:ok, {output, exit_code}} when is_binary(output) ->
        output = truncate(output)
        {:ok, %{"output" => output, "exit_code" => exit_code}}

      {:ok, {:error, reason}} ->
        {:error, reason}

      nil ->
        {:error, "Command timed out after #{timeout}ms"}
    end
  end

  defp truncate(output) when byte_size(output) > @max_output_bytes do
    binary_part(output, 0, @max_output_bytes) <>
      "\n... [truncated, #{byte_size(output)} bytes total]"
  end

  defp truncate(output), do: output
end
