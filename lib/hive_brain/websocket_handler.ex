defmodule HiveBrain.WebSocketHandler do
  @behaviour :cowboy_websocket
  require Lager
  alias HiveBrain.MessageQueue

  def init(request, opts) do
    #parameters = :cowboy_req.parse_qs(request)
    {:cowboy_websocket, request, opts}
  end

  def websocket_init(state) do
    state = {}
    {:ok, state}
  end

  def websocket_handle({:text, "ping"}, state) do
    {:reply, {:text, "pong"}, state}
  end


  def websocket_handle({:text, request}, state) do
    {:ok, request} = Poison.decode(request)
    handle_myrequest(request, state)
  end

  def handle_myrequest(%{"action" => "user_message", "message" => user_message}, state) do
    message = %{action: :inference, message: user_message}
    MessageQueue.push_message(message, "none", self())
    {:ok, state}
  end

  def websocket_info({:response, message}, state) do
    Lager.info "Forward response #{inspect(message)}"
    {:reply, json(message), state}
  end


  # No matter why we terminate, remove all of this pids subscriptions
  def websocket_terminate(_reason, _req, _state) do
    :ok
  end

  defp json(map) do
    {:ok, json_encoded} = Poison.encode(map)
    {:text, json_encoded}
  end

end
