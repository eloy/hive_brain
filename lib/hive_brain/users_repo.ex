defmodule HiveBrain.UsersRepo do
  require Lager
  use GenServer

  alias HiveBrain.MessageQueue
  @server_name :users_repo

  defmodule UserState do
    defstruct ref: nil, pid: nil, user_id: nil
  end

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def register_user(pid, user_id) do
    GenServer.call(@server_name, {:register_user, pid, user_id})
  end

  def forward_response(user_id, response) do
    GenServer.call(@server_name, {:forward_response, user_id, response})
  end

    # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{users: []}
    {:ok, state}
  end

    # Register and unregister users
  #----------------------------------------------------------------------

  def handle_call({:register_user, pid, user_id}, _from, state) do
    Lager.info("registering user")
    ref = Process.monitor(pid)
    user = %UserState{ref: ref, pid: pid, user_id: user_id}
    users = [user | state.users]
    state = %{state | users: users}

    send :message_queue, {:pop_responses, user_id}
    {:reply, {:ok, ref}, state}
  end

  def handle_call({:forward_response, user_id, response}, _from, state) do
    case Enum.find_index(state.users, fn u -> u.user_id == user_id end) do
      nil -> {:reply, :not_found, state}
      index ->
        user = Enum.at(state.users, index)
        send(user.pid, {:response, response})
        {:reply, :ok, state}
    end

  end

  # Calleed when the user is disconnected
  def handle_info({:DOWN, ref, :process, _pid, reason}, state) do
    index = Enum.find_index(state.users, fn w -> w.ref == ref end)
    user = Enum.at(state.users, index)
    Lager.info("unregistering user #{user.user_id}")
    users = List.delete_at(state.users, index)
    state = %{state | users: users}
    {:noreply, state}
  end


end
