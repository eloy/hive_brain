defmodule HiveBrain.WorkerConnection do
  require Lager
  alias HiveBrain.WorkersRepo
  @watchdog_delay 10000

  def start(socket) do
    try do
      case :ssl.handshake(socket) do
        {:ok, socket} -> setup_session(socket)
        error -> Lager.info "Connection error: #{inspect(error)}"
      end
    rescue
      e in RuntimeError -> Lager.info(e.message)
    end
  end


  defp setup_session(socket) do
    Lager.info "Connection Started"
    {:ok, ref} = WorkersRepo.register_worker(self(), "none")
    state = %{ref: ref}
    watchdog_ping(socket, state)
    connection_loop(socket, state)
  end

  defp send_msg(socket, message) do
    {:ok, json} = Poison.encode message
    :ok = :ssl.send socket, json
  end

  defp watchdog_ping(socket, state) do
    # Lager.info "Sending watchdog message"
    case send_msg socket, %{action: :ping} do
      :ok -> Process.send_after self(), :watchdog_ping, @watchdog_delay
      {:error, :closed} ->
        Lager.info "Wathdog detected connection closed"
    end
  end

  defp connection_loop(socket, state) do
    receive do
      {:ssl, socket, message} ->
        # Lager.info "message received #{inspect(data)}"
        case Poison.decode(message) do
          {:error, error} ->
            Lager.info "Invalid message received: #{message} #{inspect(error)}"
            connection_loop(socket, state)

          {:ok, data} ->
            {:ok, state} = handle_message(data, socket, state)
            connection_loop(socket, state)
        end


      {:ssl_closed, _} ->
        Lager.info "connection closed"

      {:ssl_error, _} ->
        Lager.info "ssl error"

      :disconnect ->
        :ssl.close(socket)

      :watchdog_ping ->
        watchdog_ping(socket, state)
        connection_loop(socket, state)

      {:send_message, payload, user_id, message_id} ->
        Lager.info "Sending message: #{inspect(payload)}"
        message = %{action: :inference, message: payload, user_id: user_id, message_id: message_id}
        :ok = send_msg(socket, message)
        connection_loop(socket, state)

      other ->
        Lager.info "Other: #{inspect(other)}"
        connection_loop(socket, state)
    end
  end

  defp handle_message(%{"action" => "ping"}, _socket, state), do: {:ok, state}

  defp handle_message(msg=%{"action" => "response", "message" => message, "user_id" => user_id, "message_id" => message_id}, _socket, state) do
    # Lager.info "Response Received: #{inspect(message)}"
    WorkersRepo.forward_response(state.ref, message, user_id, message_id)
    {:ok, state}
  end


  defp handle_message(msg=%{"action" => action}, _socket, state) do
    Lager.info "Invalid action: #{action} #{inspect(msg)}"
    {:ok, state}
  end


end
