defmodule HiveBrain.MessageQueue do
  require Logger
  use GenServer

  alias HiveBrain.{WorkersRepo, ClientsRepo}

  defmodule MessageState do
    defstruct id: nil, message: nil, response: nil, role: nil, ts: nil, sent: false, client_id: nil, worker_ref: nil
  end

  @server_name :message_queue

  # Responses not delivered because the client isn't registered are kept for a
  # while in case it registers again, then removed (ts is when it was received)
  @response_ttl 10 * 60
  @expire_responses_delay 60 * 1000

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def push_message(message, client_id, role) do
    GenServer.call(@server_name, {:push_message, message, client_id, role})
    WorkersRepo.notify_message_available(role)
    :ok
  end

  def pop_message(worker_ref, role) do
    GenServer.call(@server_name, {:pop_message, worker_ref, role})
  end

  def push_response(worker_ref, response, client_id, message_id) do
    GenServer.call(@server_name, {:push_response, worker_ref, response, client_id, message_id})
  end

  def worker_disconnected(worker_ref) do
    GenServer.call(@server_name, {:reset_messages_by_worker, worker_ref})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    Process.send_after(self(), :expire_responses, @expire_responses_delay)
    state = %{queue: [], next_id: 1}
    {:ok, state}
  end


  def handle_info(:expire_responses, state) do
    Process.send_after(self(), :expire_responses, @expire_responses_delay)
    limit = System.os_time(:second) - @response_ttl
    queue = Enum.reject(state.queue, fn m -> m.response != nil && m.ts < limit end)
    expired = length(state.queue) - length(queue)
    if expired > 0, do: Logger.info("Expired #{expired} undelivered responses")
    {:noreply, %{state | queue: queue}}
  end


  def handle_call({:push_message, message, client_id, role}, _from, state) do
    # Check if there is other message queued for the same client to replace it
    case Enum.find_index(state.queue, fn m -> m.sent == false && m.role == role && m.client_id == client_id end) do
      nil ->
        message_state = %MessageState{id: state.next_id, message: message, role: role, client_id: client_id, ts: System.os_time(:second)}
        queue = [message_state | state.queue]
        state = %{state | queue: queue, next_id: state.next_id + 1}
        {:reply, :ok, state}
      index ->
        message_state = Enum.at(state.queue, index)
        message_state = %{message_state | message: message}
        queue = List.replace_at(state.queue, index, message_state)
        state = %{state | queue: queue}
        {:reply, :ok, state}
    end
  end


  def handle_call({:pop_message, worker_ref, role}, _from, state) do
    case Enum.find_index(state.queue, fn m -> m.sent == false && m.role == role end) do
      nil -> {:reply, :empty, state}
      index ->
        message_state = Enum.at(state.queue, index)
        message_state = %{message_state | worker_ref: worker_ref, sent: true}
        queue = List.replace_at(state.queue, index, message_state)
        state = %{state | queue: queue}

        {:reply, {:ok, message_state.message, message_state.client_id, message_state.id}, state}
    end
  end

  def handle_info({:pop_responses, client_id}, state) do
    messages = Enum.filter(state.queue, fn m -> m.client_id == client_id && m.response != nil end)
    state = Enum.reduce(messages, state, fn(message, state) ->
      case ClientsRepo.forward_response(message.client_id, message.response) do
        :not_found -> state
        :ok ->
          index = Enum.find_index(state.queue, fn m -> m.id == message.id end)
          queue = List.delete_at(state.queue, index)
          state = %{state | queue: queue}
          state
      end
    end
    )
    {:noreply, state}
  end


  def handle_call({:push_response, worker_ref, response, client_id, message_id}, _from, state) do
    case ClientsRepo.forward_response(client_id, response) do
      :ok ->
        case Enum.find_index(state.queue, fn m -> m.id == message_id && m.client_id == client_id end) do
          nil -> {:reply, :ok, state}
          index ->
            message_state = Enum.at(state.queue, index)
            queue = List.delete_at(state.queue, index)
            state = %{state | queue: queue}
            {:reply, :ok, state}

        end
      :not_found ->
        case Enum.find_index(state.queue, fn m -> m.id == message_id && m.client_id == client_id end) do
          nil -> {:reply, :ok, state}
          index ->
            message_state = Enum.at(state.queue, index)
            message_state = %{message_state | response: response, ts: System.os_time(:second)}
            queue = List.replace_at(state.queue, index, message_state)
            state = %{state | queue: queue}
            {:reply, :ok, state}
        end
    end
  end

  def handle_call({:reset_messages_by_worker, worker_ref}, _from, state) do
    case Enum.find_index(state.queue, fn m -> m.worker_ref == worker_ref end) do
      nil -> {:reply, :not_found, state}
      index ->
        message_state = Enum.at(state.queue, index)
        message_state = %{message_state | worker_ref: nil, sent: false}
        queue = List.replace_at(state.queue, index, message_state)
        state = %{state | queue: queue}
        {:reply, :found, state}
    end
  end

  def terminate(reason, _state) do
    Logger.info "Messages Queue terminated with reason: #{inspect reason}"
  end

end
