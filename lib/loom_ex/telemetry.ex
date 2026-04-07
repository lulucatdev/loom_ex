defmodule LoomEx.Telemetry do
  @moduledoc """
  Telemetry events emitted by LoomEx.

  ## Events

  * `[:loom_ex, :agent, :start]` - Agent execution begins
  * `[:loom_ex, :agent, :stop]` - Agent execution completes
  * `[:loom_ex, :step, :start]` - Agent step begins
  * `[:loom_ex, :step, :stop]` - Agent step completes
  * `[:loom_ex, :llm, :start]` - LLM API call begins
  * `[:loom_ex, :llm, :stop]` - LLM API call completes
  * `[:loom_ex, :llm, :retry]` - LLM API call retried
  * `[:loom_ex, :tool, :start]` - Tool execution begins
  * `[:loom_ex, :tool, :stop]` - Tool execution completes
  * `[:loom_ex, :tool, :error]` - Tool execution failed
  * `[:loom_ex, :context, :compact]` - Context window compacted
  """

  @doc """
  Execute a function within a telemetry span.
  Emits start and stop/exception events.
  """
  @spec span(list(), map(), (-> {term(), map()})) :: term()
  def span(event_prefix, metadata, fun) do
    :telemetry.span(event_prefix, metadata, fun)
  end

  @doc """
  Emit a telemetry event.
  """
  @spec event(list(), map(), map()) :: :ok
  def event(event_name, measurements, metadata) do
    :telemetry.execute(event_name, measurements, metadata)
  end

  @doc """
  Attach a default log handler that prints telemetry events.
  Useful for development and debugging.
  """
  @spec attach_default_logger(keyword()) :: :ok | {:error, :already_exists}
  def attach_default_logger(opts \\ []) do
    level = Keyword.get(opts, :level, :info)

    events = [
      [:loom_ex, :agent, :start],
      [:loom_ex, :agent, :stop],
      [:loom_ex, :step, :start],
      [:loom_ex, :step, :stop],
      [:loom_ex, :llm, :start],
      [:loom_ex, :llm, :stop],
      [:loom_ex, :llm, :retry],
      [:loom_ex, :tool, :start],
      [:loom_ex, :tool, :stop],
      [:loom_ex, :tool, :error],
      [:loom_ex, :context, :compact]
    ]

    :telemetry.attach_many(
      "loom-ex-default-logger",
      events,
      &handle_event/4,
      %{level: level}
    )
  end

  @doc false
  def handle_event(event, measurements, metadata, config) do
    require Logger

    event_name = Enum.join(event, ".")
    duration = format_duration(measurements[:duration])

    msg =
      case event do
        [:loom_ex, :agent, :start] ->
          "[#{event_name}] agent=#{inspect(metadata[:agent])}"

        [:loom_ex, :agent, :stop] ->
          "[#{event_name}] agent=#{inspect(metadata[:agent])} steps=#{measurements[:steps]} #{duration}"

        [:loom_ex, :step, :start] ->
          "[#{event_name}] step=#{metadata[:step]}"

        [:loom_ex, :step, :stop] ->
          "[#{event_name}] step=#{metadata[:step]} #{duration}"

        [:loom_ex, :llm, :start] ->
          "[#{event_name}] model=#{metadata[:model]} messages=#{metadata[:message_count]}"

        [:loom_ex, :llm, :stop] ->
          "[#{event_name}] model=#{metadata[:model]} finish=#{metadata[:finish_reason]} #{duration}"

        [:loom_ex, :llm, :retry] ->
          "[#{event_name}] model=#{metadata[:model]} attempt=#{metadata[:attempt]} delay=#{measurements[:delay_ms]}ms"

        [:loom_ex, :tool, :start] ->
          "[#{event_name}] tool=#{metadata[:tool]}"

        [:loom_ex, :tool, :stop] ->
          "[#{event_name}] tool=#{metadata[:tool]} #{duration}"

        [:loom_ex, :tool, :error] ->
          "[#{event_name}] tool=#{metadata[:tool]} error=#{inspect(metadata[:error])}"

        [:loom_ex, :context, :compact] ->
          "[#{event_name}] removed=#{metadata[:removed]} kept=#{metadata[:kept]} " <>
            "tokens: #{measurements[:tokens_before]} → #{measurements[:tokens_after]}"

        _ ->
          "[#{event_name}] #{inspect(measurements)} #{inspect(metadata)}"
      end

    Logger.log(config.level, msg)
  end

  defp format_duration(nil), do: ""

  defp format_duration(duration) when is_integer(duration) do
    ms = System.convert_time_unit(duration, :native, :millisecond)
    "duration=#{ms}ms"
  end

  defp format_duration(_), do: ""
end
