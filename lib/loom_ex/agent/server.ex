defmodule LoomEx.Agent.Server do
  @moduledoc """
  GenServer-based long-lived agent for multi-turn conversations.
  Maintains conversation history across calls.
  """

  use GenServer

  alias LoomEx.{Message, Sink}
  alias LoomEx.Agent.{Runner, Result}

  defstruct [:agent, :messages, :context, :step_count]

  # --- Public API ---

  @spec start_link({module(), keyword()}) :: GenServer.on_start()
  def start_link({agent_module, opts}) do
    GenServer.start_link(__MODULE__, {agent_module, opts})
  end

  @spec call(GenServer.server(), String.t(), keyword()) :: {:ok, Result.t()} | {:error, term()}
  def call(server, message, opts \\ []) do
    timeout = Keyword.get(opts, :timeout, 300_000)
    GenServer.call(server, {:call, message, opts}, timeout)
  end

  @spec get_messages(GenServer.server()) :: [Message.t()]
  def get_messages(server) do
    GenServer.call(server, :get_messages)
  end

  # --- GenServer callbacks ---

  @impl true
  def init({agent_module, opts}) do
    context = Keyword.get(opts, :context, %{})
    system_msg = Message.system(agent_module.system_prompt(context))

    {:ok,
     %__MODULE__{
       agent: agent_module,
       messages: [system_msg],
       context: context,
       step_count: 0
     }}
  end

  @impl true
  def handle_call({:call, message_text, opts}, _from, state) do
    user_msg = Message.user(message_text)
    messages = state.messages ++ [user_msg]

    {sink_mod, sink_state} = Sink.normalize(opts[:sink])

    result =
      Runner.run_continue(
        state.agent,
        messages,
        Keyword.merge(opts, sink: {sink_mod, sink_state})
      )

    case result do
      {:ok, %Result{} = res} ->
        new_state = %{
          state
          | messages: res.messages,
            step_count: state.step_count + res.steps
        }

        {:reply, {:ok, res}, new_state}

      {:error, _} = error ->
        # On error, still keep the user message in history
        {:reply, error, %{state | messages: messages}}
    end
  end

  def handle_call(:get_messages, _from, state) do
    {:reply, state.messages, state}
  end
end
