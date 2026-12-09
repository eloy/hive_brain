defmodule HiveBrain.WorkersRepo do
  require Logger
  use GenServer

  alias HiveBrain.MessageQueue
  @server_name :workers_repo

  defmodule WorkerState do
    defstruct ref: nil, pid: nil, role: nil, busy: false
  end


  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def register_worker(pid) do
    register_worker(pid, HiveBrain.default_role)
  end

  def register_worker(pid, role) do
    GenServer.call(@server_name, {:register_worker, pid, role})
  end

  def notify_message_available(role) do
    GenServer.call(@server_name, {:notify_message_available, role})
  end

  def forward_response(worker_ref, message, client_id, message_id) do
    GenServer.call(@server_name, {:forward_response, worker_ref, message, client_id, message_id})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{workers: []}
    {:ok, state}
  end

  defp pop_message_if_free_worker(role, state) do
    case Enum.find_index(state.workers, fn w -> w.busy == false && w.role == role end) do
      nil -> {:busy, state}
      index ->
        worker = Enum.at(state.workers, index)

        # Forward a new message or set the state as not busy
        worker = pop_message(worker)

        workers = List.replace_at(state.workers, index, worker)
        state = %{state | workers: workers}
        {:ok, state}
    end

  end

  # A worker handles one message at a time: it stays busy until it responds
  defp pop_message(worker) do
    case MessageQueue.pop_message(worker.ref, worker.role) do
      :empty -> %{worker | busy: false}
      {:ok, message, client_id, message_id} ->
        send worker.pid, {:send_message, message, client_id, message_id}
        %{worker | busy: true}
    end
  end

  # Register and unregister workers
  #----------------------------------------------------------------------

  def handle_call({:register_worker, pid, role}, _from, state) do
    Logger.info("registering worker")
    ref = Process.monitor(pid)
    worker = %WorkerState{ref: ref, pid: pid, role: role}

    # Forward a new message or set the state as not busy
    worker = pop_message(worker)

    workers = [worker | state.workers]
    state = %{state | workers: workers}
    {:reply, {:ok, ref}, state}
  end

  # Calleed when the worker is disconnected
  def handle_info({:DOWN, ref, :process, _pid, reason}, state) do
    Logger.info("unregistering worker")
    index = Enum.find_index(state.workers, fn w -> w.ref == ref end)
    worker = Enum.at(state.workers, index)
    workers = List.delete_at(state.workers, index)
    state = %{state | workers: workers}

    case MessageQueue.worker_disconnected(ref) do
      :not_found -> {:noreply, state}
      :found -> {:noreply, state, {:continue, {:pop_messages, worker.role}}}
    end
  end


  def handle_call({:notify_message_available, role}, _from, state) do
    {reply, state} = pop_message_if_free_worker(role, state)
    {:reply, reply, state}
  end

  def handle_call({:forward_response, worker_ref, response, client_id, message_id}, _from, state) do
    case Enum.find_index(state.workers, fn w -> w.ref == worker_ref end) do
      nil -> {:reply, :error, state}
      index ->
        MessageQueue.push_response(worker_ref, response, client_id, message_id)
        worker = Enum.at(state.workers, index)

        # Forward a new message or set the state as not busy
        worker = pop_message(worker)

        workers = List.replace_at(state.workers, index, worker)
        state = %{state | workers: workers}
        {:reply, :ok, state}
    end
  end


  def handle_continue({:pop_messages, role}, state) do
    {_reply, state} = pop_message_if_free_worker(role, state)
    {:noreply, state}
  end

  def terminate(reason, _state) do
    Logger.info "Workers repo terminated with reason: #{inspect reason}"
  end

end
