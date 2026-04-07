defmodule LoomEx.Tools.ReadFile do
  use LoomEx.Tool

  @impl true
  def name, do: "read_file"

  @impl true
  def description, do: "Read a file's contents. Supports offset and limit for pagination."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        path: %{type: "string", description: "Path to the file to read"},
        offset: %{type: "integer", description: "Line number to start from (0-based, default: 0)"},
        limit: %{type: "integer", description: "Maximum number of lines to read (default: 2000)"}
      },
      required: ["path"]
    }
  end

  @impl true
  def execute(%{"path" => path} = args, ctx) do
    full_path = resolve_path(path, ctx)
    offset = args["offset"] || 0
    limit = args["limit"] || 2000

    case File.read(full_path) do
      {:ok, content} ->
        lines = String.split(content, "\n")
        total = length(lines)
        selected = lines |> Enum.drop(offset) |> Enum.take(limit)

        numbered =
          selected
          |> Enum.with_index(offset + 1)
          |> Enum.map(fn {line, num} -> "#{num}\t#{line}" end)
          |> Enum.join("\n")

        result = %{
          "content" => numbered,
          "total_lines" => total,
          "showing" => "#{offset + 1}-#{min(offset + limit, total)}"
        }

        {:ok, result}

      {:error, reason} ->
        {:error, "Failed to read #{path}: #{inspect(reason)}"}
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
