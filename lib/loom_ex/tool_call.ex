defmodule LoomEx.ToolCall do
  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          arguments: map() | String.t()
        }

  defstruct [:id, :name, arguments: %{}]

  @type pending :: %{
          non_neg_integer() => %{
            id: String.t() | nil,
            name: String.t() | nil,
            arguments: String.t()
          }
        }

  @spec new_pending() :: pending()
  def new_pending, do: %{}

  @spec accumulate(pending(), [map()]) :: pending()
  def accumulate(pending, tool_call_deltas) do
    Enum.reduce(tool_call_deltas, pending, fn delta, acc ->
      index = delta["index"] || 0
      existing = Map.get(acc, index, %{id: nil, name: nil, arguments: ""})

      updated = %{
        id: delta["id"] || existing.id,
        name: get_in(delta, ["function", "name"]) || existing.name,
        arguments: existing.arguments <> (get_in(delta, ["function", "arguments"]) || "")
      }

      Map.put(acc, index, updated)
    end)
  end

  @spec finalize(pending()) :: [t()]
  def finalize(pending) do
    pending
    |> Enum.sort_by(fn {index, _} -> index end)
    |> Enum.map(fn {_index, %{id: id, name: name, arguments: args_str}} ->
      arguments =
        case Jason.decode(args_str) do
          {:ok, map} when is_map(map) -> map
          _ -> %{}
        end

      %__MODULE__{id: id, name: name, arguments: arguments}
    end)
  end
end
