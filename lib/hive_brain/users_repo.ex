defmodule HiveBrain.UsersRepo do
  require Logger
  use GenServer

  alias HiveBrain.MessageQueue
  @server_name :users_repo

  defmodule UserState do
    defstruct user_id: nil, source: nil
  end

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def register_user(user_id, source) do
    GenServer.call(@server_name, {:register_user, user_id, source})
  end

  def unregister_user(user_id) do
    GenServer.call(@server_name, {:unregister_user, user_id})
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

  def handle_call({:register_user, user_id, source}, _from, state) do
    Logger.info("registering user: #{user_id} #{inspect(source)}")
    user = %UserState{user_id: user_id, source: source}
    users = [user | state.users]
    state = %{state | users: users}

    send :message_queue, {:pop_responses, user_id}
    {:reply, :ok, state}
  end

  def handle_call({:unregister_user, user_id}, _from, state) do
    case Enum.find_index(state.users, fn u -> u.user_id == user_id end) do
      nil -> {:reply, :not_found, state}
      index ->
        Logger.info("unregistering user #{user_id}")
        users = List.delete_at(state.users, index)
        state = %{state | users: users}
        {:reply, :ok, state}
    end
  end

  def handle_call({:forward_response, user_id, response}, _from, state) do
    case Enum.find_index(state.users, fn u -> u.user_id == user_id end) do
      nil -> {:reply, :not_found, state}
      index ->
        user = Enum.at(state.users, index)
        HiveBrain.forward_response(response, user.source)
        {:reply, :ok, state}
    end

  end
end
