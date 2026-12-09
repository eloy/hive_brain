defmodule HiveBrain.WorkerConnection do
  require Logger
  alias HiveBrain.WorkersRepo
  @watchdog_delay 10000

  def start(socket) do
    try do
      case :ssl.handshake(socket) do
        {:ok, socket} -> setup_session(socket)
        error -> Logger.info "Connection error: #{inspect(error)}"
      end
    rescue
      e in RuntimeError -> Logger.info(e.message)
    end
  end


  defp setup_session(socket) do
    Logger.info "Connection Started"
    {:ok, ref} = WorkersRepo.register_worker(self())
    state = %{ref: ref}
    watchdog_ping(socket, state)
    connection_loop(socket, state)
  end

  defp send_msg(socket, message) do
    {:ok, json} = Poison.encode message
    :ok = :ssl.send socket, json
  end

  defp watchdog_ping(socket, state) do
    # Logger.info "Sending watchdog message"
    case send_msg socket, %{action: :ping} do
      :ok -> Process.send_after self(), :watchdog_ping, @watchdog_delay
      {:error, :closed} ->
        Logger.info "Wathdog detected connection closed"
    end
  end

  defp connection_loop(socket, state) do
    receive do
      {:ssl, socket, message} ->
        # Logger.info "message received #{inspect(data)}"
        case Poison.decode(message) do
          {:error, error} ->
            Logger.info "Invalid message received: #{message} #{inspect(error)}"
            connection_loop(socket, state)

          {:ok, data} ->
            {:ok, state} = handle_message(data, socket, state)
            connection_loop(socket, state)
        end


      {:ssl_closed, _} ->
        Logger.info "connection closed"

      {:ssl_error, _} ->
        Logger.info "ssl error"

      :disconnect ->
        :ssl.close(socket)

      :watchdog_ping ->
        watchdog_ping(socket, state)
        connection_loop(socket, state)

      {:send_message, payload, client_id, message_id} ->
        # Logger.info "Sending message: #{inspect(payload)}"
        message = %{payload: payload, client_id: client_id, message_id: message_id}
        :ok = send_msg(socket, message)
        connection_loop(socket, state)

      other ->
        Logger.info "Other: #{inspect(other)}"
        connection_loop(socket, state)
    end
  end

  defp handle_message(%{"action" => "ping"}, _socket, state), do: {:ok, state}

  defp handle_message(msg=%{"action" => "response", "message" => message, "client_id" => client_id, "message_id" => message_id}, _socket, state) do
    # Logger.info "Response Received: #{inspect(message)}"
    WorkersRepo.forward_response(state.ref, message, client_id, message_id)
    {:ok, state}
  end

  # The worker couldn't process the message: the client gets an error response
  # and the worker is freed, so the message isn't retried
  defp handle_message(%{"action" => "error", "client_id" => client_id, "message_id" => message_id} = msg, _socket, state) do
    reason = msg["reason"] || "worker_error"
    Logger.info "Worker error for client #{client_id}: #{reason}"
    WorkersRepo.forward_response(state.ref, %{"error" => reason}, client_id, message_id)
    {:ok, state}
  end


  defp handle_message(msg=%{"action" => action}, _socket, state) do
    Logger.info "Invalid action: #{action} #{inspect(msg)}"
    {:ok, state}
  end


end
