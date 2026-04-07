defmodule LoomEx.Sink.Process do
  @behaviour LoomEx.Sink

  @impl true
  def emit(event, {pid, ref} = state) do
    send(pid, {ref, :loom_ex_event, event})
    {:ok, state}
  end
end
