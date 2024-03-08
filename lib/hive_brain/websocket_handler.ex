defmodule HiveBrain.WebSocketHandler do
  @behaviour :cowboy_websocket
  require Lager
  alias HiveBrain.{MessageQueue, UsersRepo}

  def init(request, opts) do
    parameters = :cowboy_req.parse_qs(request)
    Lager.info "WS connection started"
    Lager.info "params: #{inspect(parameters)}"
    token = List.keyfind(parameters, "token", 0)

    case validate_token(token) do
      {:ok, state} -> {:cowboy_websocket, request, state}
      :error ->
        request = :cowboy_req.reply(401, request)
        {:ok, request, opts}
    end
  end

  defp validate_token({"token", token}) do
    Lager.info "Validating token: #{inspect token}"
    if token == "123456" do
      {:ok, %{user_id: 'abc'}}
    else
      :error
    end
  end

  def websocket_init(state) do
    user_id = state.user_id
    {:ok, _ref} = UsersRepo.register_user(self(), user_id)

    welcome_message = %{action: :initialize, data: %{}}
    {:reply, json(welcome_message), state}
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
    MessageQueue.push_message(message, "none", state.user_id)
    {:ok, state}
  end

  def websocket_info({:response, message}, state) do
    Lager.info "Forward response #{inspect(message)}"
    response_message = %{action: :response, data: %{message: message}}
    {:reply, json(response_message), state}
  end


  # No matter why we terminate, remove all of this pids subscriptions
  def websocket_terminate(_reason, _req, _state) do
    Lager.info "WS connection closed"
    :ok
  end

  defp json(map) do
    {:ok, json_encoded} = Poison.encode(map)
    {:text, json_encoded}
  end

end
