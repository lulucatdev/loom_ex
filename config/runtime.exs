import Config

# Providers are configured by the consuming application.
# For local development, set environment variables:
#
#   export FIREWORKS_API_KEY=your_key_here
#
if fireworks_key = System.get_env("FIREWORKS_API_KEY") do
  config :loom_ex,
    providers: %{
      fireworks: %{
        api_key: fireworks_key,
        base_url: "https://api.fireworks.ai/inference/v1/chat/completions"
      }
    }
end

if config_env() == :prod do
  config :logger, level: :error
end
