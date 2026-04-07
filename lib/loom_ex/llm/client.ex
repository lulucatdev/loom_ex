defmodule LoomEx.LLM.Client do
  @moduledoc """
  Streaming HTTP client for OpenAI-compatible LLM APIs.
  Uses Req with a stateful SSE parser to stream responses.
  """

  alias LoomEx.LLM.{Provider, SSEParser}

  @parser_key :loom_ex_sse_parser_buffer

  @spec chat_stream(
          messages :: [map()],
          model :: String.t(),
          opts :: keyword(),
          callback :: (map() -> :ok)
        ) :: {:ok, map()} | {:error, term()}
  def chat_stream(messages, model, opts \\ [], callback) do
    case Provider.resolve(model) do
      {:ok, {provider_config, model_name}} ->
        do_stream(messages, model_name, provider_config, opts, callback)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp do_stream(messages, model_name, provider_config, opts, callback) do
    body =
      %{
        "model" => model_name,
        "messages" => messages,
        "stream" => true,
        "stream_options" => %{"include_usage" => true}
      }
      |> maybe_put("temperature", opts[:temperature])
      |> maybe_put("max_tokens", opts[:max_tokens])
      |> maybe_put_tools(opts[:tools])
      |> maybe_put("tool_choice", opts[:tool_choice])
      |> Map.merge(opts[:extra_body] || %{})

    headers = build_headers(provider_config, opts)
    timeout = opts[:timeout] || Application.get_env(:loom_ex, :request_timeout, 300_000)

    # Use process dictionary for SSE parser buffer (stays in calling process)
    Process.put(@parser_key, SSEParser.new())

    try do
      result =
        Req.post(
          url: provider_config.base_url,
          headers: headers,
          json: body,
          receive_timeout: timeout,
          connect_options: [timeout: 30_000],
          into: fn {:data, data}, {req, resp} ->
            buffer = Process.get(@parser_key)
            {new_buffer, events} = SSEParser.parse(buffer, data)
            Process.put(@parser_key, new_buffer)

            Enum.each(events, fn event ->
              callback.(event)
            end)

            {:cont, {req, resp}}
          end
        )

      case result do
        {:ok, %Req.Response{status: 200}} ->
          {:ok, %{}}

        {:ok, %Req.Response{status: status, body: body}} ->
          {:error, {:http_error, status, body}}

        {:error, exception} ->
          {:error, exception}
      end
    after
      Process.delete(@parser_key)
    end
  end

  defp build_headers(provider_config, opts) do
    headers = [
      {"authorization", "Bearer #{provider_config.api_key}"},
      {"content-type", "application/json"}
    ]

    headers =
      if session_id = opts[:session_id] do
        [{"x-session-affinity", session_id} | headers]
      else
        headers
      end

    headers
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp maybe_put_tools(map, nil), do: map
  defp maybe_put_tools(map, []), do: map
  defp maybe_put_tools(map, tools), do: Map.put(map, "tools", tools)
end
