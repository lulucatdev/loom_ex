defmodule LoomEx.Models do
  @moduledoc """
  Dynamic model metadata registry backed by models.dev.

  Fetches model data from `https://models.dev/api.json` at startup,
  caches in ETS for O(1) lookups. Gracefully degrades if fetch fails.

  ## Usage

      # Look up by LoomEx model string
      LoomEx.Models.get("anthropic/claude-sonnet-4-6-20250514")
      #=> %LoomEx.Models.Model{context_window: 1_000_000, ...}

      # Specific fields with nil fallback
      LoomEx.Models.context_window("fireworks/kimi-k2p5")
      #=> 131072

      LoomEx.Models.supports_tools?("fireworks/kimi-k2p5")
      #=> true
  """

  use GenServer

  alias LoomEx.Models.Model
  alias LoomEx.LLM.Provider

  require Logger

  @api_url "https://models.dev/api.json"
  @table :loom_ex_models
  @default_ttl_ms 24 * 60 * 60 * 1000

  # --- Public API ---

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Look up a model by LoomEx model string (e.g. "fireworks/accounts/fireworks/models/kimi-k2p5").
  Returns nil if not found.
  """
  @spec get(String.t()) :: Model.t() | nil
  def get(model_string) do
    {provider, model_path} = Provider.parse_model(model_string)
    provider_str = Atom.to_string(provider)

    # 1. Exact match on {provider, model_path}
    case :ets.lookup(@table, {provider_str, model_path}) do
      [{_, model}] ->
        model

      [] ->
        # 2. Suffix match: last path segment (e.g., "kimi-k2p5" from "accounts/fireworks/models/kimi-k2p5")
        suffix = model_path |> String.split("/") |> List.last()

        case find_by_suffix(provider_str, suffix) do
          %Model{} = model ->
            model

          nil ->
            # 3. Try prefix match: find a model whose ID starts with or contains the suffix
            find_by_prefix(provider_str, suffix)
        end
    end
  rescue
    ArgumentError -> nil
  end

  @doc "Get context window for a model string. Returns nil if unknown."
  @spec context_window(String.t()) :: pos_integer() | nil
  def context_window(model_string) do
    case get(model_string) do
      %Model{context_window: cw} -> cw
      nil -> nil
    end
  end

  @doc "Check if a model supports tool calling."
  @spec supports_tools?(String.t()) :: boolean()
  def supports_tools?(model_string) do
    case get(model_string) do
      %Model{supports_tools: v} -> v
      nil -> false
    end
  end

  @doc "Check if a model supports reasoning/thinking."
  @spec supports_reasoning?(String.t()) :: boolean()
  def supports_reasoning?(model_string) do
    case get(model_string) do
      %Model{supports_reasoning: v} -> v
      nil -> false
    end
  end

  @doc "Get pricing info. Returns `{input_cost, output_cost}` per 1M tokens, or nil."
  @spec cost(String.t()) :: {float(), float()} | nil
  def cost(model_string) do
    case get(model_string) do
      %Model{cost_per_1m_input: i, cost_per_1m_output: o} when not is_nil(i) -> {i, o}
      _ -> nil
    end
  end

  @doc "Force refresh the model registry from models.dev."
  @spec refresh() :: :ok | {:error, term()}
  def refresh do
    GenServer.call(__MODULE__, :refresh, 30_000)
  end

  @doc "Get the count of loaded models."
  @spec count() :: non_neg_integer()
  def count do
    :ets.info(@table, :size)
  rescue
    ArgumentError -> 0
  end

  # --- GenServer callbacks ---

  @impl true
  def init(opts) do
    table = :ets.new(@table, [:set, :named_table, :public, read_concurrency: true])
    ttl = Keyword.get(opts, :ttl_ms, @default_ttl_ms)

    # Fetch asynchronously to not block startup
    send(self(), :fetch)

    {:ok, %{table: table, ttl: ttl}}
  end

  @impl true
  def handle_info(:fetch, state) do
    do_fetch()
    schedule_refresh(state.ttl)
    {:noreply, state}
  end

  @impl true
  def handle_call(:refresh, _from, state) do
    result = do_fetch()
    {:reply, result, state}
  end

  # --- Internal ---

  defp do_fetch do
    Logger.info("[LoomEx.Models] Fetching model registry from #{@api_url}")

    case Req.get(url: @api_url, receive_timeout: 30_000) do
      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) ->
        count = populate_ets(body)
        Logger.info("[LoomEx.Models] Loaded #{count} models from #{map_size(body)} providers")
        :ok

      {:ok, %Req.Response{status: status}} ->
        Logger.warning("[LoomEx.Models] Failed to fetch: HTTP #{status}")
        {:error, {:http_error, status}}

      {:error, reason} ->
        Logger.warning("[LoomEx.Models] Failed to fetch: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp populate_ets(data) do
    count =
      Enum.reduce(data, 0, fn {provider_id, provider_data}, acc ->
        models = provider_data["models"] || %{}

        Enum.reduce(models, acc, fn {model_id, model_data}, inner_acc ->
          model = Model.from_json(model_id, model_data, provider_id)

          # Store with exact key
          :ets.insert(@table, {{provider_id, model_id}, model})

          # Also store with suffix key for fuzzy matching
          suffix = model_id |> String.split("/") |> List.last()

          if suffix != model_id do
            :ets.insert(@table, {{provider_id, suffix}, model})
          end

          inner_acc + 1
        end)
      end)

    count
  end

  defp find_by_suffix(provider_str, suffix) do
    case :ets.lookup(@table, {provider_str, suffix}) do
      [{_, model}] -> model
      [] -> nil
    end
  end

  # Search all models for a provider where the model ID starts with the query
  # E.g., query "claude-sonnet-4-6-20250514" matches "claude-sonnet-4-6"
  # or query "claude-sonnet-4-6" matches "claude-sonnet-4-6-20250514"
  defp find_by_prefix(provider_str, query) do
    # Get all models for this provider and find best prefix match
    :ets.match(@table, {{provider_str, :"$1"}, :"$2"})
    |> Enum.find_value(fn [model_id, model] ->
      if String.starts_with?(query, model_id) or String.starts_with?(model_id, query) do
        model
      end
    end)
  end

  defp schedule_refresh(ttl) do
    Process.send_after(self(), :fetch, ttl)
  end
end
