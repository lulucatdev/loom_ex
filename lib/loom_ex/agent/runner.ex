defmodule LoomEx.Agent.Runner do
  @moduledoc """
  Core agent execution loop. Runs LLM → tool calls → execute → LLM → ... → stop.
  """

  alias LoomEx.{Message, ToolCall, Tool, Sink, Context}
  alias LoomEx.LLM.Retry
  alias LoomEx.Agent.Result

  require Logger

  @spec run(module(), [Message.t()], keyword()) :: {:ok, Result.t()} | {:error, term()}
  def run(agent_module, messages, opts \\ []) do
    context = opts[:context] || %{}
    {sink_mod, sink_state} = Sink.normalize(opts[:sink])

    system_msg = Message.system(agent_module.system_prompt(context))
    messages = [system_msg | messages]

    run_continue(agent_module, messages, opts, context, sink_mod, sink_state)
  end

  @doc """
  Continue running an agent with pre-existing messages (including system prompt).
  Used by GenServer for multi-turn conversations.
  """
  @spec run_continue(module(), [Message.t()], keyword()) :: {:ok, Result.t()} | {:error, term()}
  def run_continue(agent_module, messages, opts \\ []) do
    context = opts[:context] || %{}
    {sink_mod, sink_state} = Sink.normalize(opts[:sink])
    run_continue(agent_module, messages, opts, context, sink_mod, sink_state)
  end

  defp run_continue(agent_module, messages, _opts, context, sink_mod, sink_state) do
    tools = agent_module.tools()
    tools_by_name = Map.new(tools, fn t -> {t.name(), t} end)
    tool_schemas = Enum.map(tools, &Tool.to_openai_schema/1)

    :telemetry.execute(
      [:loom_ex, :agent, :start],
      %{},
      %{agent: agent_module, context: context}
    )

    {:ok, sink_state} = sink_mod.emit({:agent_start, agent_module}, sink_state)
    start_time = System.monotonic_time()

    result =
      loop(
        agent_module,
        messages,
        tool_schemas,
        tools_by_name,
        context,
        sink_mod,
        sink_state,
        _step = 0
      )

    duration = System.monotonic_time() - start_time

    case result do
      {:ok, res} ->
        :telemetry.execute(
          [:loom_ex, :agent, :stop],
          %{duration: duration, steps: res.steps},
          %{agent: agent_module, result: res.finish_reason}
        )

      {:error, err} ->
        :telemetry.execute(
          [:loom_ex, :agent, :stop],
          %{duration: duration, steps: 0},
          %{agent: agent_module, result: {:error, err}}
        )
    end

    result
  end

  defp loop(agent, messages, schemas, tools_by_name, ctx, sink_mod, sink_state, step) do
    max_steps = agent.max_steps()

    if step >= max_steps do
      {:ok, _sink_state} = sink_mod.emit({:agent_finish, :max_steps}, sink_state)
      {:ok, %Result{messages: messages, steps: step, finish_reason: :max_steps}}
    else
      # Auto-resolve context_window from models.dev, fallback to agent callback
      context_window =
        case LoomEx.Models.context_window(agent.model()) do
          nil -> agent.context_window()
          cw -> cw
        end

      # Auto-compact context if needed
      {messages, _compacted} =
        Context.maybe_compact(messages, context_window: context_window)

      :telemetry.execute([:loom_ex, :step, :start], %{}, %{agent: agent, step: step})
      {:ok, sink_state} = sink_mod.emit({:step_start, step}, sink_state)
      step_start = System.monotonic_time()

      case stream_llm_step(messages, agent, schemas, sink_mod, sink_state) do
        {:ok, {text, reasoning, pending_tools, finish_reason, usage, sink_state}} ->
          tool_calls = ToolCall.finalize(pending_tools)

          sink_state =
            Enum.reduce(tool_calls, sink_state, fn tc, ss ->
              {:ok, ss} = sink_mod.emit({:tool_call_complete, tc}, ss)
              ss
            end)

          assistant_msg = build_assistant_message(text, reasoning, tool_calls)
          messages = messages ++ [assistant_msg]

          {:ok, sink_state} = sink_mod.emit({:step_finish, step, finish_reason}, sink_state)

          :telemetry.execute(
            [:loom_ex, :step, :stop],
            %{duration: System.monotonic_time() - step_start},
            %{agent: agent, step: step}
          )

          if tool_calls == [] do
            {:ok, _sink_state} = sink_mod.emit({:agent_finish, :ok}, sink_state)
            {:ok, %Result{messages: messages, steps: step + 1, finish_reason: :stop, usage: usage}}
          else
            {results, sink_state} =
              execute_tools(tool_calls, tools_by_name, ctx, sink_mod, sink_state)

            result_messages =
              Enum.map(results, fn {tc, result} ->
                Message.tool_result(tc.id, result)
              end)

            messages = messages ++ result_messages

            step_info = %{
              step: step,
              tool_calls: tool_calls,
              tool_results: results
            }

            case agent.on_step(step_info, ctx) do
              :continue ->
                loop(agent, messages, schemas, tools_by_name, ctx, sink_mod, sink_state, step + 1)

              :stop ->
                {:ok, _} = sink_mod.emit({:agent_finish, :stopped}, sink_state)
                {:ok, %Result{messages: messages, steps: step + 1, finish_reason: :callback_stop, usage: usage}}

              {:stop, _reason} ->
                {:ok, _} = sink_mod.emit({:agent_finish, :stopped}, sink_state)
                {:ok, %Result{messages: messages, steps: step + 1, finish_reason: :callback_stop, usage: usage}}
            end
          end

        {:error, reason} ->
          case agent.on_error(reason, ctx) do
            {:stop, error} ->
              {:ok, _} = sink_mod.emit({:error, error}, sink_state)
              {:error, error}

            {:retry, _opts} ->
              loop(agent, messages, schemas, tools_by_name, ctx, sink_mod, sink_state, step)
          end
      end
    end
  end

  @stream_state_key :loom_ex_stream_state

  defp stream_llm_step(messages, agent, tool_schemas, sink_mod, sink_state) do
    wire_messages = Enum.map(messages, &Message.to_openai/1)

    Process.put(@stream_state_key, %{
      text: "",
      reasoning: "",
      pending: ToolCall.new_pending(),
      finish: nil,
      usage: nil,
      sink_state: sink_state
    })

    opts = [
      temperature: agent.temperature(),
      tools: tool_schemas,
      extra_body: agent.extra_body()
    ]

    :telemetry.execute(
      [:loom_ex, :llm, :start],
      %{},
      %{model: agent.model(), message_count: length(wire_messages)}
    )

    llm_start = System.monotonic_time()

    # Use retry wrapper for resilient LLM calls
    result =
      Retry.chat_stream_with_retry(wire_messages, agent.model(), opts, fn event ->
        state = Process.get(@stream_state_key)
        new_state = process_sse_event(event, state, sink_mod)
        Process.put(@stream_state_key, new_state)
      end)

    final = Process.get(@stream_state_key)
    Process.delete(@stream_state_key)

    :telemetry.execute(
      [:loom_ex, :llm, :stop],
      %{duration: System.monotonic_time() - llm_start},
      %{model: agent.model(), finish_reason: final.finish || "unknown"}
    )

    case result do
      {:ok, _} ->
        {:ok,
         {final.text, final.reasoning, final.pending, final.finish || "stop", final.usage,
          final.sink_state}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp process_sse_event(event, state, sink_mod) do
    delta = get_in(event, ["choices", Access.at(0), "delta"]) || %{}
    finish_reason = get_in(event, ["choices", Access.at(0), "finish_reason"])
    usage = event["usage"]

    state = if finish_reason, do: %{state | finish: finish_reason}, else: state
    state = if is_map(usage), do: %{state | usage: usage}, else: state

    state = process_text(delta, state, sink_mod)
    state = process_reasoning(delta, state, sink_mod)
    state = process_tool_calls(delta, state, sink_mod)

    state
  end

  defp process_text(delta, state, sink_mod) do
    case delta["content"] do
      content when is_binary(content) and content != "" ->
        {:ok, sink_state} = sink_mod.emit({:text_delta, content}, state.sink_state)
        %{state | text: state.text <> content, sink_state: sink_state}

      _ ->
        state
    end
  end

  defp process_reasoning(delta, state, sink_mod) do
    reasoning = delta["reasoning"] || delta["reasoning_content"]

    case reasoning do
      r when is_binary(r) and r != "" ->
        {:ok, sink_state} = sink_mod.emit({:reasoning_delta, r}, state.sink_state)
        %{state | reasoning: state.reasoning <> r, sink_state: sink_state}

      _ ->
        state
    end
  end

  defp process_tool_calls(delta, state, sink_mod) do
    case delta["tool_calls"] do
      tcs when is_list(tcs) and tcs != [] ->
        new_pending = ToolCall.accumulate(state.pending, tcs)

        sink_state =
          Enum.reduce(tcs, state.sink_state, fn tc_delta, ss ->
            index = tc_delta["index"] || 0

            cond do
              tc_delta["id"] != nil ->
                name = get_in(tc_delta, ["function", "name"])
                {:ok, ss} = sink_mod.emit({:tool_call_start, tc_delta["id"], name}, ss)
                ss

              get_in(tc_delta, ["function", "arguments"]) != nil ->
                id = get_in(new_pending, [index, :id])
                args_fragment = get_in(tc_delta, ["function", "arguments"])
                {:ok, ss} = sink_mod.emit({:tool_call_args_delta, id, args_fragment}, ss)
                ss

              true ->
                ss
            end
          end)

        %{state | pending: new_pending, sink_state: sink_state}

      _ ->
        state
    end
  end

  defp execute_tools(tool_calls, tools_by_name, context, sink_mod, sink_state) do
    tasks =
      Enum.map(tool_calls, fn tc ->
        tool_module = Map.get(tools_by_name, tc.name)

        Task.Supervisor.async_nolink(LoomEx.TaskSupervisor, fn ->
          :telemetry.execute(
            [:loom_ex, :tool, :start],
            %{},
            %{tool: tc.name, tool_call_id: tc.id}
          )

          tool_start = System.monotonic_time()

          result =
            if tool_module do
              try do
                tool_module.execute(tc.arguments, context)
              rescue
                e -> {:error, Exception.message(e)}
              end
            else
              {:error, "Unknown tool: #{tc.name}"}
            end

          duration = System.monotonic_time() - tool_start

          case result do
            {:ok, _} ->
              :telemetry.execute(
                [:loom_ex, :tool, :stop],
                %{duration: duration},
                %{tool: tc.name, tool_call_id: tc.id}
              )

            {:error, err} ->
              :telemetry.execute(
                [:loom_ex, :tool, :error],
                %{duration: duration},
                %{tool: tc.name, tool_call_id: tc.id, error: err}
              )
          end

          result
        end)
      end)

    results = Task.yield_many(tasks, timeout: 30_000)

    {tool_results, sink_state} =
      results
      |> Enum.zip(tool_calls)
      |> Enum.map_reduce(sink_state, fn {{_task, result}, tc}, ss ->
        formatted =
          case result do
            {:ok, {:ok, value}} -> format_result(value)
            {:ok, {:error, reason}} -> %{"error" => inspect(reason)}
            nil -> %{"error" => "Tool execution timed out after 30s"}
            {:exit, reason} -> %{"error" => "Tool crashed: #{inspect(reason)}"}
          end

        {:ok, ss} = sink_mod.emit({:tool_result, tc.id, formatted}, ss)
        {{tc, formatted}, ss}
      end)

    {tool_results, sink_state}
  end

  defp build_assistant_message(text, reasoning, tool_calls) do
    msg = Message.assistant(text, if(tool_calls == [], do: nil, else: tool_calls))

    if reasoning != "" do
      %{msg | reasoning_content: reasoning}
    else
      msg
    end
  end

  defp format_result(value) when is_binary(value), do: value
  defp format_result(value) when is_map(value), do: value
  defp format_result(value), do: %{"result" => inspect(value)}
end
