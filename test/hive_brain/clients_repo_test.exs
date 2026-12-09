defmodule HiveBrain.ClientsRepoTest do
  use ExUnit.Case, async: false

  alias HiveBrain.ClientsRepo

  defp client_id, do: "client-#{System.unique_integer([:positive])}"

  # Process that forwards everything it receives to the test
  defp spawn_source do
    test_pid = self()
    spawn_link(fn -> forward_loop(test_pid) end)
  end

  defp forward_loop(test_pid) do
    receive do
      msg ->
        send(test_pid, {:source_received, self(), msg})
        forward_loop(test_pid)
    end
  end

  test "forward_response/2 sends the response to the registered source" do
    id = client_id()
    :ok = HiveBrain.register_client(id, self())
    assert ClientsRepo.forward_response(id, "hello") == :ok
    assert_receive {:response, "hello"}
  end

  test "forward_response/2 returns :not_found for unknown clients" do
    assert ClientsRepo.forward_response(client_id(), "hello") == :not_found
  end

  test "registering a client again replaces the previous source" do
    id = client_id()
    old_source = spawn_source()
    new_source = spawn_source()
    :ok = HiveBrain.register_client(id, old_source)
    :ok = HiveBrain.register_client(id, new_source)

    ClientsRepo.forward_response(id, "hello")

    assert_receive {:source_received, ^new_source, {:response, "hello"}}
    refute_receive {:source_received, ^old_source, _}, 100
    assert map_size(Map.filter(:sys.get_state(:clients_repo).clients, fn {key, _} -> key == id end)) == 1
  end

  test "unregister_client/2 removes the client registered with that source" do
    id = client_id()
    :ok = HiveBrain.register_client(id, self())
    assert HiveBrain.unregister_client(id, self()) == :ok
    assert ClientsRepo.forward_response(id, "hello") == :not_found
    assert HiveBrain.unregister_client(id, self()) == :not_found
  end

  test "unregister_client/2 with a replaced source keeps the new registration" do
    id = client_id()
    old_source = spawn_source()
    :ok = HiveBrain.register_client(id, old_source)
    :ok = HiveBrain.register_client(id, self())

    assert HiveBrain.unregister_client(id, old_source) == :not_found
    assert ClientsRepo.forward_response(id, "hello") == :ok
    assert_receive {:response, "hello"}
  end

  test "clients are independent" do
    a = client_id()
    b = client_id()
    source_a = spawn_source()
    source_b = spawn_source()
    :ok = HiveBrain.register_client(a, source_a)
    :ok = HiveBrain.register_client(b, source_b)

    ClientsRepo.forward_response(a, "for a")
    HiveBrain.unregister_client(b, source_b)

    assert_receive {:source_received, ^source_a, {:response, "for a"}}
    refute_receive {:source_received, ^source_b, _}, 100
    assert ClientsRepo.forward_response(a, "again") == :ok
  end
end
