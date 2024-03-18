defmodule HiveBrain do
  require Lager

  alias HiveBrain.{MessageQueue, UsersRepo}

  def register_user(user_id, source) do
    UsersRepo.register_user(user_id, source)
  end

  def unregister_user(user_id) do
    UsersRepo.unregister_user(user_id)
  end

  def forward_response(response, source) do
    server = source.server
    {module, method, params} = source.response_callback
    :rpc.call server, module, method, [params, response]
  end

  def push_message(message, role, user_id) do
    MessageQueue.push_message(message, role, user_id)
  end
end
