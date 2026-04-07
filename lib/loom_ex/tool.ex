defmodule LoomEx.Tool do
  @callback name() :: String.t()
  @callback description() :: String.t()
  @callback parameters() :: map()
  @callback execute(args :: map(), context :: map()) :: {:ok, term()} | {:error, term()}

  defmacro __using__(_opts) do
    quote do
      @behaviour LoomEx.Tool
    end
  end

  @spec to_openai_schema(module()) :: map()
  def to_openai_schema(tool_module) do
    %{
      "type" => "function",
      "function" => %{
        "name" => tool_module.name(),
        "description" => tool_module.description(),
        "parameters" => deep_stringify_keys(tool_module.parameters())
      }
    }
  end

  defp deep_stringify_keys(map) when is_map(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), deep_stringify_keys(v)}
      {k, v} when is_binary(k) -> {k, deep_stringify_keys(v)}
    end)
  end

  defp deep_stringify_keys(list) when is_list(list) do
    Enum.map(list, &deep_stringify_keys/1)
  end

  defp deep_stringify_keys(value), do: value
end
