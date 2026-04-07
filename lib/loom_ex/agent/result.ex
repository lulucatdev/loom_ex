defmodule LoomEx.Agent.Result do
  @type t :: %__MODULE__{
          messages: [LoomEx.Message.t()],
          steps: non_neg_integer(),
          finish_reason: :stop | :max_steps | :error | :callback_stop,
          usage: map() | nil
        }

  defstruct [:messages, :steps, :finish_reason, :usage]
end
