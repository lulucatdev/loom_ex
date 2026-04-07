defmodule LoomEx.Event do
  @type t ::
          {:text_delta, String.t()}
          | {:reasoning_delta, String.t()}
          | {:tool_call_start, id :: String.t(), name :: String.t()}
          | {:tool_call_args_delta, id :: String.t(), fragment :: String.t()}
          | {:tool_call_complete, LoomEx.ToolCall.t()}
          | {:tool_result, id :: String.t(), result :: term()}
          | {:step_start, step :: non_neg_integer()}
          | {:step_finish, step :: non_neg_integer(), finish_reason :: String.t()}
          | {:agent_start, module()}
          | {:agent_finish, term()}
          | {:error, term()}
end
