defmodule LoomEx.Sink.Callback do
  @behaviour LoomEx.Sink

  @impl true
  def emit(event, fun) when is_function(fun, 1) do
    fun.(event)
    {:ok, fun}
  end
end
