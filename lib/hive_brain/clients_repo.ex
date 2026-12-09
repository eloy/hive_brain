defmodule HiveBrain.ClientsRepo do
  @moduledoc """
  Routes responses to the registered clients.

  A client is whatever the integration uses to identify who must receive the
  responses (e.g. a chat session). There is a single registration per
  client_id: registering again replaces the previous source.
  """
  require Logger
  use GenServer

  @server_name :clients_repo

  defmodule ClientState do
    defstruct client_id: nil, source: nil
  end

  def start_link() do
    GenServer.start_link(__MODULE__, :ok, name: @server_name)
  end

  def register_client(client_id, source) do
    GenServer.call(@server_name, {:register_client, client_id, source})
  end

  def unregister_client(client_id, source) do
    GenServer.call(@server_name, {:unregister_client, client_id, source})
  end

  def forward_response(client_id, response) do
    GenServer.call(@server_name, {:forward_response, client_id, response})
  end

  # callbacks
  #----------------------------------------------------------------------

  def init(:ok) do
    state = %{clients: %{}}
    {:ok, state}
  end

  # Register and unregister clients
  #----------------------------------------------------------------------

  def handle_call({:register_client, client_id, source}, _from, state) do
    Logger.info("registering client: #{client_id} #{inspect(source)}")
    client = %ClientState{client_id: client_id, source: source}
    state = %{state | clients: Map.put(state.clients, client_id, client)}

    # Deliver the responses received while the client wasn't registered
    send :message_queue, {:pop_responses, client_id}
    {:reply, :ok, state}
  end

  # Only the current source can unregister the client, so a late unregister of
  # a replaced source doesn't remove the new registration
  def handle_call({:unregister_client, client_id, source}, _from, state) do
    case Map.fetch(state.clients, client_id) do
      {:ok, %ClientState{source: ^source}} ->
        Logger.info("unregistering client #{client_id}")
        state = %{state | clients: Map.delete(state.clients, client_id)}
        {:reply, :ok, state}
      _ -> {:reply, :not_found, state}
    end
  end

  def handle_call({:forward_response, client_id, response}, _from, state) do
    case Map.fetch(state.clients, client_id) do
      {:ok, client} ->
        HiveBrain.forward_response(response, client.source)
        {:reply, :ok, state}
      :error -> {:reply, :not_found, state}
    end
  end
end
