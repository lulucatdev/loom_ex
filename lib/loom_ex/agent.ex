defmodule LoomEx.Agent do
  @callback system_prompt(context :: map()) :: String.t()
  @callback tools() :: [module()]
  @callback model() :: String.t()
  @callback max_steps() :: pos_integer()
  @callback temperature() :: float()
  @callback extra_body() :: map()
  @callback on_step(step_info :: map(), context :: map()) :: :continue | :stop | {:stop, term()}
  @callback on_error(error :: term(), context :: map()) :: {:retry, map()} | {:stop, term()}
  @callback context_window() :: pos_integer()

  defmacro __using__(_opts) do
    quote do
      @behaviour LoomEx.Agent

      @impl true
      def max_steps, do: 10

      @impl true
      def temperature, do: 0.1

      @impl true
      def extra_body, do: %{}

      @impl true
      def on_step(_step_info, _context), do: :continue

      @impl true
      def on_error(error, _context), do: {:stop, error}

      @impl true
      def context_window, do: 128_000

      defoverridable max_steps: 0,
                     temperature: 0,
                     extra_body: 0,
                     on_step: 2,
                     on_error: 2,
                     context_window: 0
    end
  end
end
