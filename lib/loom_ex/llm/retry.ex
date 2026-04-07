defmodule LoomEx.LLM.Retry do
  @moduledoc """
  Exponential backoff retry wrapper for LLM API calls.
  Retries on transient errors (429, 5xx, connection errors).
  """

  alias LoomEx.LLM.Client

  require Logger

  @default_max_retries 5
  @default_base_delay_ms 1000
  @max_delay_ms 30_000

  @spec chat_stream_with_retry(
          messages :: [map()],
          model :: String.t(),
          opts :: keyword(),
          callback :: (map() -> :ok),
          retry_opts :: keyword()
        ) :: {:ok, map()} | {:error, term()}
  def chat_stream_with_retry(messages, model, opts, callback, retry_opts \\ []) do
    max_retries = Keyword.get(retry_opts, :max_retries, @default_max_retries)
    base_delay = Keyword.get(retry_opts, :base_delay_ms, @default_base_delay_ms)

    do_retry(messages, model, opts, callback, 0, max_retries, base_delay)
  end

  defp do_retry(messages, model, opts, callback, attempt, max_retries, base_delay) do
    case Client.chat_stream(messages, model, opts, callback) do
      {:ok, result} ->
        {:ok, result}

      {:error, reason} = error ->
        if attempt < max_retries and retryable?(reason) do
          delay = compute_delay(attempt, base_delay)

          Logger.warning(
            "[LoomEx.Retry] Attempt #{attempt + 1}/#{max_retries} failed: #{inspect(reason)}. " <>
              "Retrying in #{delay}ms..."
          )

          :telemetry.execute(
            [:loom_ex, :llm, :retry],
            %{delay_ms: delay},
            %{model: model, attempt: attempt + 1, error: reason}
          )

          Process.sleep(delay)
          do_retry(messages, model, opts, callback, attempt + 1, max_retries, base_delay)
        else
          error
        end
    end
  end

  defp compute_delay(attempt, base_delay) do
    delay = min(base_delay * Integer.pow(2, attempt), @max_delay_ms)
    # Add 10% jitter
    jitter = trunc(delay * 0.1 * :rand.uniform())
    delay + jitter
  end

  @doc """
  Determines if an error is retryable (transient).
  """
  @spec retryable?(term()) :: boolean()
  def retryable?({:http_error, status, _body}) when status in [429, 500, 502, 503, 529], do: true
  def retryable?(%Req.TransportError{}), do: true
  def retryable?(%Mint.TransportError{}), do: true
  def retryable?({:closed, _}), do: true
  def retryable?(:timeout), do: true
  def retryable?(_), do: false
end
