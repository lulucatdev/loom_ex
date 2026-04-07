defmodule LoomEx.Tools.Glob do
  use LoomEx.Tool

  @max_results 200

  @impl true
  def name, do: "glob"

  @impl true
  def description, do: "Find files matching a glob pattern. Returns a list of file paths."

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        pattern: %{
          type: "string",
          description: "Glob pattern, e.g. '**/*.ex', 'src/**/*.ts', '*.json'"
        },
        path: %{
          type: "string",
          description: "Base directory to search from (default: current directory)"
        }
      },
      required: ["pattern"]
    }
  end

  @impl true
  def execute(%{"pattern" => pattern} = args, ctx) do
    base_path = args["path"] || "."
    full_path = resolve_path(base_path, ctx)

    full_pattern = Path.join(full_path, pattern)
    matches = Path.wildcard(full_pattern)

    # Make paths relative to base_path for cleaner output
    relative =
      Enum.map(matches, fn match ->
        Path.relative_to(match, full_path)
      end)
      |> Enum.sort()

    total = length(relative)
    truncated = Enum.take(relative, @max_results)

    result = %{
      "files" => truncated,
      "count" => min(total, @max_results),
      "total" => total
    }

    result =
      if total > @max_results do
        Map.put(result, "truncated", true)
      else
        result
      end

    {:ok, result}
  end

  defp resolve_path(path, ctx) do
    if Path.type(path) == :absolute do
      path
    else
      Path.join(ctx[:cwd] || ".", path)
    end
  end
end
