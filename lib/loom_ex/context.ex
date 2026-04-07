defmodule LoomEx.Context do
  @moduledoc """
  Context window management. Auto-compacts messages when estimated
  token count exceeds a threshold, preserving conversation coherence.
  """

  alias LoomEx.Message

  @default_context_window 128_000
  @default_compact_ratio 0.6
  @default_bytes_per_token 4

  @spec maybe_compact([Message.t()], keyword()) :: {[Message.t()], boolean()}
  def maybe_compact(messages, opts \\ []) do
    context_window = Keyword.get(opts, :context_window, @default_context_window)
    compact_ratio = Keyword.get(opts, :compact_ratio, @default_compact_ratio)
    bytes_per_token = Keyword.get(opts, :bytes_per_token, @default_bytes_per_token)

    threshold = trunc(context_window * compact_ratio)
    msg_tokens = Enum.map(messages, &estimate_message_tokens(&1, bytes_per_token))
    total = Enum.sum(msg_tokens)

    if total <= threshold do
      {messages, false}
    else
      compact_to_budget(messages, msg_tokens, threshold)
    end
  end

  @spec estimate_tokens([Message.t()], keyword()) :: non_neg_integer()
  def estimate_tokens(messages, opts \\ []) do
    bytes_per_token = Keyword.get(opts, :bytes_per_token, @default_bytes_per_token)
    messages |> Enum.map(&estimate_message_tokens(&1, bytes_per_token)) |> Enum.sum()
  end

  defp compact_to_budget(messages, msg_tokens, budget) do
    count = length(messages)

    if count <= 2 do
      {messages, false}
    else
      placeholder = Message.user("[Earlier conversation omitted for context window management]")
      placeholder_tokens = 20
      first_tokens = Enum.at(msg_tokens, 0)
      remaining_budget = budget - first_tokens - placeholder_tokens

      if remaining_budget <= 0 do
        # First message alone exceeds budget — keep last 2
        {Enum.take(messages, -2), true}
      else
        # Walk backwards from end, accumulating messages within budget
        tail_start = find_tail_start(msg_tokens, remaining_budget, count)
        tail_start = max(tail_start, 2)
        tail_start = find_safe_tail_start(messages, tail_start, count)

        if tail_start >= count do
          {messages, false}
        else
          first_msg = Enum.at(messages, 0)
          tail_msgs = Enum.drop(messages, tail_start)
          compacted = [first_msg, placeholder | tail_msgs]

          :telemetry.execute(
            [:loom_ex, :context, :compact],
            %{
              tokens_before: Enum.sum(msg_tokens),
              tokens_after:
                first_tokens + placeholder_tokens + Enum.sum(Enum.drop(msg_tokens, tail_start))
            },
            %{removed: tail_start - 1, kept: 1 + length(tail_msgs)}
          )

          {compacted, true}
        end
      end
    end
  end

  defp find_tail_start(msg_tokens, remaining_budget, count) do
    msg_tokens
    |> Enum.with_index()
    |> Enum.reverse()
    |> Enum.reduce_while({count, 0}, fn {tokens, idx}, {start, acc} ->
      if idx == 0 do
        {:halt, {start, acc}}
      else
        new_acc = acc + tokens

        if new_acc <= remaining_budget do
          {:cont, {idx, new_acc}}
        else
          {:halt, {start, acc}}
        end
      end
    end)
    |> elem(0)
  end

  # Don't break tool_call/tool_result pairs
  defp find_safe_tail_start(_messages, start_idx, count) when start_idx >= count, do: start_idx

  defp find_safe_tail_start(messages, start_idx, count) do
    msg = Enum.at(messages, start_idx)

    cond do
      # Starting on a tool result — skip forward past all consecutive tool results
      msg.role == :tool ->
        new_start =
          messages
          |> Enum.drop(start_idx)
          |> Enum.take_while(&(&1.role == :tool))
          |> length()
          |> Kernel.+(start_idx)

        min(new_start, count)

      # Previous is assistant with tool_calls — include it
      start_idx > 0 ->
        prev = Enum.at(messages, start_idx - 1)

        if prev.role == :assistant and is_list(prev.tool_calls) and prev.tool_calls != [] do
          start_idx - 1
        else
          start_idx
        end

      true ->
        start_idx
    end
  end

  defp estimate_message_tokens(msg, bytes_per_token) do
    content_bytes =
      case msg.content do
        nil -> 0
        c when is_binary(c) -> byte_size(c)
        _ -> 0
      end

    tool_bytes =
      case msg.tool_calls do
        nil ->
          0

        [] ->
          0

        tcs ->
          Enum.reduce(tcs, 0, fn tc, acc ->
            args_size =
              case tc.arguments do
                a when is_map(a) -> byte_size(Jason.encode!(a))
                a when is_binary(a) -> byte_size(a)
                _ -> 0
              end

            acc + byte_size(tc.name || "") + args_size + 20
          end)
      end

    reasoning_bytes =
      case msg.reasoning_content do
        nil -> 0
        r -> byte_size(r)
      end

    div(content_bytes + tool_bytes + reasoning_bytes + 10, bytes_per_token)
  end
end
