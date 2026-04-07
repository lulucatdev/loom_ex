defmodule LoomEx.Tools.WriteFile do
  use LoomEx.Tool

  @impl true
  def name, do: "write_file"

  @impl true
  def description, do: "Write content to a file. Creates parent directories if needed."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        path: %{type: "string", description: "Path to the file to write"},
        content: %{type: "string", description: "Content to write to the file"}
      },
      required: ["path", "content"]
    }
  end

  @impl true
  def execute(%{"path" => path, "content" => content}, ctx) do
    full_path = resolve_path(path, ctx)
    dir = Path.dirname(full_path)

    with :ok <- File.mkdir_p(dir),
         :ok <- File.write(full_path, content) do
      {:ok, %{"path" => full_path, "bytes_written" => byte_size(content)}}
    else
      {:error, reason} ->
        {:error, "Failed to write #{path}: #{inspect(reason)}"}
    end
  end

  defp resolve_path(path, ctx) do
    if Path.type(path) == :absolute do
      path
    else
      Path.join(ctx[:cwd] || ".", path)
    end
  end
end
