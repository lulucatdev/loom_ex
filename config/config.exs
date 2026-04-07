import Config

config :loom_ex,
  providers: %{},
  default_provider: :openrouter,
  request_timeout: 300_000

# Suppress noisy logs in prod (CLI binary)
if config_env() == :prod do
  config :logger, level: :warning
end
