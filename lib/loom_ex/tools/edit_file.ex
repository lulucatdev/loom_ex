defmodule LoomEx.Tools.EditFile do
  use LoomEx.Tool

  @impl true
  def name, do: "edit_file"

  @impl true
  def description do
    "Replace a specific string in a file. The old_string must appear exactly once in the file."
  end

  @impl true
  def parameters do
    %{
      type: "object",
      properties: %{
        path: %{type: "string", description: "Path to the file to edit"},
        old_string: %{type: "string", description: "The exact text to find and replace"},
        new_string: %{type: "string", description: "The replacement text"}
      },
      required: ["path", "old_string", "new_string"]
    }
  end

  @impl true
  def execute(%{"path" => path, "old_string" => old_str, "new_string" => new_str}, ctx) do
    full_path = resolve_path(path, ctx)

    case File.read(full_path) do
      {:ok, content} ->
        occurrences = count_occurrences(content, old_str)

        cond do
          occurrences == 0 ->
            {:error, "old_string not found in #{path}"}

          occurrences > 1 ->
            {:error,
             "old_string found #{occurrences} times in #{path}. Must be unique. Provide more context to make it unique."}

          true ->
            new_content = String.replace(content, old_str, new_str, global: false)

            case File.write(full_path, new_content) do
              :ok -> {:ok, %{"path" => full_path, "status" => "edited"}}
              {:error, reason} -> {:error, "Failed to write #{path}: #{inspect(reason)}"}
            end
        end

      {:error, reason} ->
        {:error, "Failed to read #{path}: #{inspect(reason)}"}
    end
  end

  defp count_occurrences(string, substring) do
    parts = String.split(string, substring)
    length(parts) - 1
  end

  defp resolve_path(path, ctx) do
    if Path.type(path) == :absolute do
      path
    else
      Path.join(ctx[:cwd] || ".", path)
    end
  end
end
