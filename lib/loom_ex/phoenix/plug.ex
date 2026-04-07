if Code.ensure_loaded?(Plug.Conn) do
  defmodule LoomEx.Phoenix.Plug do
    @moduledoc """
    Phoenix controller integration for LoomEx agents.

    ## Usage in a Phoenix controller

        defmodule MyAppWeb.AgentController do
          use MyAppWeb, :controller

          def chat(conn, %{"messages" => messages}) do
            {conn, _result} = LoomEx.Phoenix.Plug.stream_agent(conn, MyApp.ChatAgent, messages)
            conn
          end
        end
    """

    alias LoomEx.Message

    @spec stream_agent(Plug.Conn.t(), module(), [map()], keyword()) ::
            {Plug.Conn.t(), {:ok, LoomEx.Agent.Result.t()} | {:error, term()}}
    def stream_agent(conn, agent_module, raw_messages, opts \\ []) do
      messages = Enum.map(raw_messages, &parse_message/1)
      sink_state = LoomEx.Phoenix.SSESink.init(conn)

      result =
        LoomEx.run(
          agent_module,
          messages,
          Keyword.merge(opts, sink: {LoomEx.Phoenix.SSESink, sink_state})
        )

      {sink_state.conn, result}
    end

    defp parse_message(%{"role" => "system", "content" => content}) do
      Message.system(content)
    end

    defp parse_message(%{"role" => "user", "content" => content}) do
      Message.user(content)
    end

    defp parse_message(%{"role" => "assistant"} = msg) do
      Message.from_openai(msg)
    end

    defp parse_message(%{"role" => "tool"} = msg) do
      Message.from_openai(msg)
    end

    defp parse_message(msg) when is_map(msg) do
      Message.from_openai(msg)
    end
  end
end
