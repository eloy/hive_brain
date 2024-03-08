defmodule HiveBrain.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {Task.Supervisor, name: HiveBrain.TaskSupervisor},
      HiveBrain.Router.worker,
      %{id: WorkersRepo, start: {HiveBrain.WorkersRepo, :start_link, []}},
      %{id: UsersRepo, start: {HiveBrain.UsersRepo, :start_link, []}},
      %{id: MessageQueue, start: {HiveBrain.MessageQueue, :start_link, []}},
      %{id: WorkersListener, start: {HiveBrain.WorkersListener, :start, []}}
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: HiveBrain.Supervisor]
    Supervisor.start_link(children, opts)
  end

  def version() do
    Application.spec(:hive_brain, :vsn) |> to_string()
  end
end
