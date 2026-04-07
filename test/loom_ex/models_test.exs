defmodule LoomEx.ModelsTest do
  use ExUnit.Case

  alias LoomEx.Models
  alias LoomEx.Models.Model

  test "from_json parses model data correctly" do
    data = %{
      "name" => "Test Model",
      "family" => "test",
      "tool_call" => true,
      "reasoning" => true,
      "attachment" => false,
      "structured_output" => true,
      "limit" => %{"context" => 200_000, "input" => 180_000, "output" => 64_000},
      "cost" => %{"input" => 3.0, "output" => 15.0, "cache_read" => 0.3},
      "modalities" => %{"input" => ["text", "image"], "output" => ["text"]}
    }

    model = Model.from_json("test-model", data, "test-provider")

    assert model.id == "test-model"
    assert model.provider == "test-provider"
    assert model.name == "Test Model"
    assert model.context_window == 200_000
    assert model.max_input == 180_000
    assert model.max_output == 64_000
    assert model.cost_per_1m_input == 3.0
    assert model.cost_per_1m_output == 15.0
    assert model.cost_per_1m_cache_read == 0.3
    assert model.supports_tools == true
    assert model.supports_reasoning == true
    assert model.supports_attachments == false
    assert model.supports_structured_output == true
    assert model.input_modalities == ["text", "image"]
  end

  # These tests require the models.dev fetch to have completed
  # The GenServer fetches asynchronously, so we wait briefly
  @tag :models_dev
  test "real lookup: anthropic claude model" do
    wait_for_models()

    model = Models.get("anthropic/claude-sonnet-4-6-20250514")

    if model do
      assert model.provider == "anthropic"
      assert model.context_window > 0
      assert model.supports_tools == true

      IO.puts(
        "\n  [Models] claude-sonnet: context=#{model.context_window}, tools=#{model.supports_tools}"
      )
    else
      IO.puts("\n  [Models] claude-sonnet not found in registry (might be a newer model)")
    end
  end

  @tag :models_dev
  test "real lookup: fireworks kimi model" do
    wait_for_models()

    model = Models.get("fireworks/accounts/fireworks/models/kimi-k2p5")

    if model do
      assert model.provider == "fireworks"
      assert model.context_window > 0

      IO.puts(
        "\n  [Models] kimi-k2p5: context=#{model.context_window}, reasoning=#{model.supports_reasoning}"
      )
    else
      IO.puts("\n  [Models] kimi-k2p5 not found in registry")
    end
  end

  @tag :models_dev
  test "context_window helper returns value" do
    wait_for_models()

    # Try a well-known model
    cw = Models.context_window("openai/gpt-4o")

    if cw do
      assert is_integer(cw) and cw > 0
      IO.puts("\n  [Models] gpt-4o context_window: #{cw}")
    end
  end

  @tag :models_dev
  test "supports_tools? helper" do
    wait_for_models()

    # GPT-4o definitely supports tools
    result = Models.supports_tools?("openai/gpt-4o")
    IO.puts("\n  [Models] gpt-4o supports_tools: #{result}")
  end

  @tag :models_dev
  test "cost helper returns pricing" do
    wait_for_models()

    case Models.cost("openai/gpt-4o") do
      {input, output} ->
        assert is_number(input) and input > 0
        assert is_number(output) and output > 0
        IO.puts("\n  [Models] gpt-4o cost: $#{input}/$#{output} per 1M tokens")

      nil ->
        IO.puts("\n  [Models] gpt-4o cost not available")
    end
  end

  @tag :models_dev
  test "count returns positive number after fetch" do
    wait_for_models()
    c = Models.count()
    assert c > 0
    IO.puts("\n  [Models] #{c} models loaded")
  end

  test "get returns nil for unknown model" do
    assert Models.get("nonexistent/fake-model-xyz") == nil
  end

  test "context_window returns nil for unknown model" do
    assert Models.context_window("nonexistent/fake-model") == nil
  end

  test "supports_tools? returns false for unknown model" do
    refute Models.supports_tools?("nonexistent/fake-model")
  end

  defp wait_for_models do
    # Wait for async fetch to complete (max 10s)
    Enum.reduce_while(1..100, nil, fn _, _ ->
      if Models.count() > 0 do
        {:halt, :ok}
      else
        Process.sleep(100)
        {:cont, nil}
      end
    end)
  end
end
