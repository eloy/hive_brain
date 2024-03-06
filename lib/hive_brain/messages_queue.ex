defmodule HiveBrain.MessageQueue do
  require Lager
  use GenServer

  alias HiveBrain.WorkersRepo

  defmodule MessageState do
    defstruct message: nil, role: nil, sent: false, sender_pid: nil, worker_ref: nil
  end

  @server_name :message_queue

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def push_message(message, role, sender_pid) do
    GenServer.call(@server_name, {:push_message, message, role, sender_pid})
    WorkersRepo.notify_message_available(role)
    :ok
  end

  def pop_message(role, worker_ref) do
    GenServer.call(@server_name, {:pop_message, role, worker_ref})
  end


  def push_response(worker_ref, response) do
    GenServer.call(@server_name, {:push_response, worker_ref, response})
  end

  def worker_disconnected(worker_ref) do
    GenServer.call(@server_name, {:reset_messages_by_worker, worker_ref})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{queue: []}
    {:ok, state}
  end


  def handle_call({:push_message, message, role, sender_pid}, _from, state) do
    message_state = %MessageState{message: message, role: role, sender_pid: sender_pid}
    queue = [message_state | state.queue]
    state = %{state | queue: queue}
    {:reply, :ok, state}
  end


  def handle_call({:pop_message, role, worker_ref}, _from, state) do
    case Enum.find_index(state.queue, fn m -> m.sent == false && m.role == role end) do
      nil -> {:reply, :empty, state}
      index ->
        message_state = Enum.at(state.queue, index)
        message_state = %{message_state | worker_ref: worker_ref, sent: true}
        queue = List.replace_at(state.queue, index, message_state)
        state = %{state | queue: queue}
        {:reply, {:ok, message_state.message}, state}
    end
  end


  def handle_call({:push_response, worker_ref, response}, _from, state) do
    case Enum.find_index(state.queue, fn m -> m.worker_ref == worker_ref end) do
      nil -> {:reply, :error, state}
      index ->
        message_state = Enum.at(state.queue, index)
        send(message_state.sender_pid, {:response, response})
        queue = List.delete_at(state.queue, index)
        state = %{state | queue: queue}
        {:reply, :ok, state}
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

  def terminate(reason, state) do
    Lager.info "Messages Queue terminated with reason: #{inspect reason}"
  end

end
