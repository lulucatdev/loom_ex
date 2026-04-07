defmodule LoomEx.LLM.ProviderTest do
  use ExUnit.Case, async: true

  alias LoomEx.LLM.Provider

  test "parse_model splits on first slash" do
    assert Provider.parse_model("fireworks/accounts/fireworks/models/kimi") ==
             {:fireworks, "accounts/fireworks/models/kimi"}
  end

  test "parse_model with simple provider/model" do
    assert Provider.parse_model("openrouter/gpt-4o") == {:openrouter, "gpt-4o"}
  end

  test "parse_model defaults to configured default provider" do
    Application.put_env(:loom_ex, :default_provider, :openrouter)
    assert Provider.parse_model("bare-model") == {:openrouter, "bare-model"}
  end

  test "resolve with configured provider returns config" do
    Application.put_env(:loom_ex, :providers, %{
      test: %{api_key: "test-key", base_url: "http://localhost:4000/v1/chat/completions"}
    })

    assert {:ok, {config, "test-model"}} = Provider.resolve("test/test-model")
    assert config.api_key == "test-key"
  end

  test "resolve with unknown provider returns error" do
    Application.put_env(:loom_ex, :providers, %{})
    assert {:error, :unknown_provider} = Provider.resolve("unknown/model")
  end
end
