if Code.ensure_loaded?(Plug.Conn) do
  defmodule LoomEx.Phoenix.SSESink do
    @moduledoc """
    A LoomEx.Sink that translates LoomEx events into AI SDK Data Stream Protocol v2
    and writes them as SSE to a Plug.Conn.
    """

    @behaviour LoomEx.Sink

    defstruct [:conn, :message_id, :reasoning_id, :in_reasoning]

    @type t :: %__MODULE__{
            conn: Plug.Conn.t(),
            message_id: String.t(),
            reasoning_id: String.t() | nil,
            in_reasoning: boolean()
          }

    @spec init(Plug.Conn.t()) :: t()
    def init(conn) do
      message_id = generate_id()

      conn =
        conn
        |> Plug.Conn.put_resp_content_type("text/event-stream")
        |> Plug.Conn.put_resp_header("cache-control", "no-cache")
        |> Plug.Conn.put_resp_header("connection", "keep-alive")
        |> Plug.Conn.put_resp_header("x-vercel-ai-ui-message-stream", "v1")
        |> Plug.Conn.send_chunked(200)

      %__MODULE__{
        conn: conn,
        message_id: message_id,
        reasoning_id: nil,
        in_reasoning: false
      }
    end

    # --- Sink behaviour ---

    @impl LoomEx.Sink
    def emit({:agent_start, _module}, state) do
      state = send_event(state, %{"type" => "start", "messageId" => state.message_id})
      {:ok, state}
    end

    def emit({:step_start, 0}, state) do
      state = send_event(state, %{"type" => "text-start", "id" => state.message_id})
      {:ok, state}
    end

    def emit({:step_start, _step}, state) do
      state = send_event(state, %{"type" => "start-step"})
      state = send_event(state, %{"type" => "text-start", "id" => state.message_id})
      {:ok, state}
    end

    def emit({:text_delta, delta}, state) do
      state = close_reasoning_if_open(state)

      state =
        send_event(state, %{
          "type" => "text-delta",
          "id" => state.message_id,
          "delta" => delta
        })

      {:ok, state}
    end

    def emit({:reasoning_delta, delta}, state) do
      state = open_reasoning_if_needed(state)

      state =
        send_event(state, %{
          "type" => "reasoning-delta",
          "id" => state.reasoning_id,
          "delta" => delta
        })

      {:ok, state}
    end

    def emit({:tool_call_complete, tc}, state) do
      state = close_reasoning_if_open(state)

      state =
        send_event(state, %{
          "type" => "tool-input-start",
          "toolCallId" => tc.id,
          "toolName" => tc.name
        })

      state =
        send_event(state, %{
          "type" => "tool-input-available",
          "toolCallId" => tc.id,
          "toolName" => tc.name,
          "input" => tc.arguments
        })

      {:ok, state}
    end

    def emit({:step_finish, _step, finish_reason}, state) do
      state = close_reasoning_if_open(state)
      state = send_event(state, %{"type" => "text-end", "id" => state.message_id})

      state =
        if finish_reason in ["tool_calls", "tool_calls"] do
          send_event(state, %{"type" => "finish-step"})
        else
          send_event(state, %{"type" => "finish", "finishReason" => finish_reason || "stop"})
        end

      {:ok, state}
    end

    def emit({:agent_finish, _result}, state) do
      {:ok, conn} = Plug.Conn.chunk(state.conn, "data: [DONE]\n\n")
      {:ok, %{state | conn: conn}}
    end

    def emit({:error, error}, state) do
      error_text = if is_binary(error), do: error, else: inspect(error)
      state = send_event(state, %{"type" => "error", "errorText" => error_text})
      {:ok, state}
    end

    # Skip events that don't map to AI SDK protocol
    def emit({:tool_call_start, _, _}, state), do: {:ok, state}
    def emit({:tool_call_args_delta, _, _}, state), do: {:ok, state}
    def emit({:tool_result, _, _}, state), do: {:ok, state}

    # --- Internal ---

    defp open_reasoning_if_needed(%{in_reasoning: true} = state), do: state

    defp open_reasoning_if_needed(state) do
      reasoning_id = "reasoning-#{generate_id()}"

      state =
        send_event(state, %{
          "type" => "reasoning-start",
          "id" => reasoning_id
        })

      %{state | reasoning_id: reasoning_id, in_reasoning: true}
    end

    defp close_reasoning_if_open(%{in_reasoning: false} = state), do: state

    defp close_reasoning_if_open(state) do
      state =
        send_event(state, %{
          "type" => "reasoning-end",
          "id" => state.reasoning_id
        })

      %{state | reasoning_id: nil, in_reasoning: false}
    end

    defp send_event(state, event) do
      json = Jason.encode!(event)
      {:ok, conn} = Plug.Conn.chunk(state.conn, "data: #{json}\n\n")
      %{state | conn: conn}
    end

    defp generate_id do
      :crypto.strong_rand_bytes(12) |> Base.url_encode64(padding: false)
    end
  end
end
