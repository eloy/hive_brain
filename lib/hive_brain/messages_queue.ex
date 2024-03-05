defmodule HiveBrain.MessageQueue do
  require Lager
  use GenServer

  alias HiveBrain.WorkersRepo

  defmodule MessageState do
    defstruct message: nil, role: nil, sent: false, sender_pid: nil, worker_ref: nil
  end


  @server_name MessageQueue

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def push_message(message, role, sender_pid) do
    GenServer.call(@server_name, {:push_message, message, role, sender_pid})
  end

  def pop_response(worker_ref, message) do
    GenServer.call(@server_name, {:pop_response, worker_ref, message})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{queue: []}
    {:ok, state}
  end

  defp send_message(message_state) do
    case WorkersRepo.send_message(message_state.message, message_state.role) do
      :busy -> message_state
      {:ok, worker_ref} -> %{message_state | worker_ref: worker_ref, sent: true}
    end
  end

  def handle_call({:push_message, message, role, sender_pid}, _from, state) do
    message_state = %MessageState{message: message, role: role, sender_pid: sender_pid}
    message_state = send_message(message_state)
    queue = [message_state | state.queue]
    state = %{state | queue: queue}
    {:reply, :ok, state}
  end


  def handle_call({:pop_response, worker_ref, message}, from, state) do
    case Enum.find_index(state.queue, fn w -> w.worker_ref == worker_ref end) do
      nil -> {:reply, :error, state}
      index ->
        message_state = Enum.at(state.queue, index)
        send(message_state.sender_pid, {:response, message})
        queue = List.delete_at(state.queue, index)
        state = %{state | queue: queue}
        {:reply, :ok, state}
    end
  end
end
