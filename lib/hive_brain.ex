defmodule HiveBrain do
  require Logger

  alias HiveBrain.{MessageQueue, UsersRepo}

  @integration_mode Application.get_env(:hive_brain, :integration_mode)

  def default_role, do: "default"

  def register_user(user_id, source) do
    UsersRepo.register_user(user_id, source)
  end

  def unregister_user(user_id) do
    UsersRepo.unregister_user(user_id)
  end

  def push_message(message, user_id) do
    push_message(message, user_id, default_role())
  end

  def push_message(message, user_id, role) do
    MessageQueue.push_message(message, user_id, role)
  end

  def forward_response(response, source) do
    case @integration_mode do
      :embedded -> forward_response_embedded(response, source)
      _ -> forward_response_node(response, source)
    end
  end


  defp forward_response_node(response, source) do
    server = source.server
    {module, method, params} = source.response_callback
    :rpc.call server, module, method, [params, response]
  end

  defp forward_response_embedded(response, source) do
    send source, {:response, response}
  end
end
