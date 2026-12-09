defmodule HiveBrain.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    {:ok, config} = read_config()

    children = [
      {Task.Supervisor, name: HiveBrain.TaskSupervisor},
      %{id: WorkersRepo, start: {HiveBrain.WorkersRepo, :start_link, []}},
      %{id: ClientsRepo, start: {HiveBrain.ClientsRepo, :start_link, []}},
      %{id: MessageQueue, start: {HiveBrain.MessageQueue, :start_link, []}},
      # %{id: WorkersListener, start: {HiveBrain.WorkersListener, :start_link, [config]}}
      HiveBrain.WorkersListener.child_spec(config)
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: HiveBrain.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp read_config do
    config_file = Application.get_env(:hive_brain, :config_file)
    YamlElixir.read_from_file(config_file)
  end

  def version() do
    Application.spec(:hive_brain, :vsn) |> to_string()
  end
end
