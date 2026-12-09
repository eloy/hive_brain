defmodule HiveBrain do
  require Logger

  alias HiveBrain.{MessageQueue, ClientsRepo}

  @integration_mode Application.get_env(:hive_brain, :integration_mode)

  def default_role, do: "default"

  # client_id identifies who receives the responses of the pushed messages.
  # Registering the same client_id again replaces the previous source
  def register_client(client_id, source) do
    ClientsRepo.register_client(client_id, source)
  end

  # Ignored if the client was registered again with another source
  def unregister_client(client_id, source) do
    ClientsRepo.unregister_client(client_id, source)
  end

  def push_message(message, client_id) do
    push_message(message, client_id, default_role())
  end

  def push_message(message, client_id, role) do
    MessageQueue.push_message(message, client_id, role)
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
