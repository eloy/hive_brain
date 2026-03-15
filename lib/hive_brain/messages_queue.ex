defmodule HiveBrain.MessageQueue do
  require Lager
  use GenServer

  alias HiveBrain.{WorkersRepo, UsersRepo}

  defmodule MessageState do
    defstruct id: nil, message: nil, response: nil, role: nil, ts: nil, sent: false, user_id: nil, worker_ref: nil
  end

  @server_name :message_queue

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def push_message(message, user_id, role) do
    GenServer.call(@server_name, {:push_message, message, user_id, role})
    WorkersRepo.notify_message_available(role)
    :ok
  end

  def pop_message(worker_ref, role) do
    GenServer.call(@server_name, {:pop_message, worker_ref, role})
  end

  def push_response(worker_ref, response, user_id, message_id) do
    GenServer.call(@server_name, {:push_response, worker_ref, response, user_id, message_id})
  end

  def worker_disconnected(worker_ref) do
    GenServer.call(@server_name, {:reset_messages_by_worker, worker_ref})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{queue: [], next_id: 1}
    {:ok, state}
  end

  def handle_call({:push_message, message, user_id, role}, _from, state) do
    Lager.info("Message received #{role}")
    # Check if there is other message queued for the same user to replace it
    case Enum.find_index(state.queue, fn m -> m.sent == false && m.role == role && m.user_id == user_id end) do
      nil ->
        message_state = %MessageState{id: state.next_id, message: message, role: role, user_id: user_id, ts: System.os_time(:second)}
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

        {:reply, {:ok, message_state.message, message_state.user_id, message_state.id}, state}
    end
  end

  def handle_info({:pop_responses, user_id}, state) do
    messages = Enum.filter(state.queue, fn m -> m.user_id == user_id && m.response != nil end)
    state = Enum.reduce(messages, state, fn(message, state) ->
      case UsersRepo.forward_response(message.user_id, message.response) do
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


  def handle_call({:push_response, worker_ref, response, user_id, message_id}, _from, state) do
    case UsersRepo.forward_response(user_id, response) do
      :ok ->
        case Enum.find_index(state.queue, fn m -> m.id == message_id && m.user_id == user_id end) do
          nil -> {:reply, :ok, state}
          index ->
            message_state = Enum.at(state.queue, index)
            queue = List.delete_at(state.queue, index)
            state = %{state | queue: queue}
            {:reply, :ok, state}

        end
      :not_found ->
        case Enum.find_index(state.queue, fn m -> m.id == message_id && m.user_id == user_id end) do
          nil -> {:reply, :ok, state}
          index ->
            message_state = Enum.at(state.queue, index)
            message_state = %{message_state | response: response}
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
    Lager.info "Messages Queue terminated with reason: #{inspect reason}"
  end

end
