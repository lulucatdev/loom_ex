defmodule LoomEx.Sink do
  @callback emit(event :: LoomEx.Event.t(), state :: term()) :: {:ok, term()} | {:error, term()}

  @spec normalize(term()) :: {module(), term()}
  def normalize(fun) when is_function(fun, 1), do: {LoomEx.Sink.Callback, fun}
  def normalize({pid, ref}) when is_pid(pid), do: {LoomEx.Sink.Process, {pid, ref}}
  def normalize({module, state}) when is_atom(module), do: {module, state}
  def normalize(nil), do: {LoomEx.Sink.Callback, fn _event -> :ok end}
end
