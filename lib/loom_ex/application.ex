defmodule LoomEx.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {Task.Supervisor, name: LoomEx.TaskSupervisor},
      {DynamicSupervisor, name: LoomEx.AgentSupervisor, strategy: :one_for_one},
      {LoomEx.Models, []}
    ]

    opts = [strategy: :one_for_one, name: LoomEx.Supervisor]
    {:ok, pid} = Supervisor.start_link(children, opts)

    maybe_run_cli()

    {:ok, pid}
  end

  defp maybe_run_cli do
    if Code.ensure_loaded?(Burrito.Util.Args) do
      # get_bin_path() returns :not_in_burrito when NOT inside a Burrito binary.
      # This is the reliable guard — argv() can return stale process args in dev/test.
      case Burrito.Util.Args.get_bin_path() do
        :not_in_burrito ->
          :ok

        _bin_path ->
          args = Burrito.Util.Args.argv()
          Process.sleep(200)
          LoomEx.CLI.main(args)
          System.halt(0)
      end
    end
  end
end
