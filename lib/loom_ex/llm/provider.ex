defmodule LoomEx.LLM.Provider do
  @type provider_config :: %{api_key: String.t(), base_url: String.t()}

  @spec parse_model(String.t()) :: {atom(), String.t()}
  def parse_model(model_string) do
    case String.split(model_string, "/", parts: 2) do
      [provider, model_name] ->
        {String.to_existing_atom(provider), model_name}

      [model_name] ->
        default = Application.get_env(:loom_ex, :default_provider, :openrouter)
        {default, model_name}
    end
  rescue
    ArgumentError ->
      # Atom doesn't exist yet — create it (only for known provider strings)
      [provider, model_name] = String.split(model_string, "/", parts: 2)
      {String.to_atom(provider), model_name}
  end

  @spec resolve(String.t()) ::
          {:ok, {provider_config(), String.t()}} | {:error, :unknown_provider}
  def resolve(model_string) do
    {provider, model_name} = parse_model(model_string)
    providers = Application.get_env(:loom_ex, :providers, %{})

    case Map.get(providers, provider) do
      nil -> {:error, :unknown_provider}
      config -> {:ok, {config, model_name}}
    end
  end
end
