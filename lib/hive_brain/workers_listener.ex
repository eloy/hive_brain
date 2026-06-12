defmodule HiveBrain.WorkersListener do
  use Task
  require Logger

  def start_link(config) do
    Task.start_link(__MODULE__, :run, [config])
  end


  def run(config) do
    Logger.info "Starting the app"
    port = config["workers_port"]
    certs_root = Application.get_env(:hive_brain, :certs_root)
    cert_file = "#{certs_root}/server_cert.pem"
    key_file = "#{certs_root}/server_cert.key"

    :ok = :ssl.start()

    {:ok, socket} = :ssl.listen(port, [:binary, packet: 2, active: true, reuseaddr: true, secure_renegotiate: true, certfile: cert_file, keyfile: key_file])
    Logger.info "Accepting connections on port #{port}"
    loop_acceptor(socket)
  end

  # Accept connections from remote workers
  defp loop_acceptor(socket) do
    case :ssl.transport_accept(socket) do
      {:error, _reason} -> loop_acceptor(socket)
      {:ok, client} ->
        {:ok, pid} = Task.Supervisor.start_child(HiveBrain.TaskSupervisor, fn -> HiveBrain.WorkerConnection.start(client) end)
        :ok = :ssl.controlling_process(client, pid)
        loop_acceptor(socket)
    end
  end

end
