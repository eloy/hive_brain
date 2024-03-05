defmodule HiveBrain.WorkersRepo do
  require Lager
  use GenServer

  alias HiveBrain.MessageQueue
  @server_name WorkersRepo

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def register_worker(pid, role) do
    GenServer.call(@server_name, {:register_worker, pid, role})
  end

  def send_message(message, role) do
    GenServer.call(@server_name, {:send_message, message, role})
  end

  def forward_response(worker_ref, message) do
    GenServer.call(@server_name, {:forward_response, worker_ref, message})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{workers: []}
    {:ok, state}
  end


  def handle_call({:send_message, message, role}, _from, state) do
    case Enum.find_index(state.workers, fn w -> w.busy == false && w.role == role end) do
      nil -> {:reply, :busy, state}
      index ->
        worker = Enum.at(state.workers, index)
        worker = %{worker | busy: true}
        workers = List.replace_at(state.workers, index, worker)
        state = %{state | workers: workers}

        send worker.pid, {:send_message, message}
        {:reply, {:ok, worker.ref}, state}
    end
  end

  def handle_call({:forward_response, worker_ref, message}, _from, state) do
    case Enum.find_index(state.workers, fn w -> w.ref == worker_ref end) do
      nil -> {:reply, :error, state}
      index ->
        MessageQueue.pop_response(worker_ref, message)

        worker = Enum.at(state.workers, index)
        worker = %{worker | busy: false}
        workers = List.replace_at(state.workers, index, worker)
        state = %{state | workers: workers}
        {:reply, :ok, state}
    end

  end

  def handle_call({:register_worker, pid, role}, _from, state) do
    Lager.info("registering worker")
    ref = Process.monitor(pid)
    workers = state.workers
    workers = [%{ref: ref, pid: pid, role: role, busy: false} | workers]
    state = %{state | workers: workers}
    {:reply, {:ok, ref}, state}
  end


  def handle_info({:DOWN, ref, :process, _pid, reason}, state) do
    Lager.info("unregistering worker")
    workers = Enum.filter(state.workers, fn w -> w.ref != ref end)
    state = %{state | workers: workers}
    {:noreply, state}
  end
end
