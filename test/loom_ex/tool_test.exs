defmodule LoomEx.ToolTest do
  use ExUnit.Case, async: true

  alias LoomEx.Tool

  defmodule SampleTool do
    use LoomEx.Tool

    @impl true
    def name, do: "sample"

    @impl true
    def description, do: "A sample tool."

    @impl true
    def parameters do
      %{
        type: "object",
        properties: %{
          query: %{type: "string", description: "Search query"},
          count: %{type: "integer"}
        },
        required: ["query"]
      }
    end

    @impl true
    def execute(%{"query" => q}, _ctx), do: {:ok, "result for #{q}"}
  end

  test "to_openai_schema generates correct format" do
    schema = Tool.to_openai_schema(SampleTool)

    assert schema["type"] == "function"
    assert schema["function"]["name"] == "sample"
    assert schema["function"]["description"] == "A sample tool."

    params = schema["function"]["parameters"]
    assert params["type"] == "object"
    assert params["properties"]["query"]["type"] == "string"
    assert params["properties"]["count"]["type"] == "integer"
    assert params["required"] == ["query"]
  end

  test "deep_stringify_keys converts atom keys" do
    schema = Tool.to_openai_schema(SampleTool)
    params = schema["function"]["parameters"]

    # All keys should be strings
    assert is_binary(hd(Map.keys(params)))
    assert is_binary(hd(Map.keys(params["properties"])))
  end
end
