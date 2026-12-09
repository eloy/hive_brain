defmodule HiveBrainTest do
  # End to end routing with fake workers (processes that forward to the test
  # what the WorkerConnection would send to the remote worker)
  use ExUnit.Case, async: false

  alias HiveBrain.WorkersRepo

  # WorkersRepo and MessageQueue are global: start every test without workers
  # and without queued messages
  setup do
    wait_until(fn -> :sys.get_state(:workers_repo).workers == [] end)
    :sys.replace_state(:message_queue, fn state -> %{state | queue: []} end)
    :ok
  end

  defp client_id, do: "client-#{System.unique_integer([:positive])}"

  defp spawn_forwarder(tag) do
    test_pid = self()
    pid = spawn(fn -> forward_loop(test_pid, tag) end)
    on_exit(fn -> Process.exit(pid, :kill) end)
    pid
  end

  defp forward_loop(test_pid, tag) do
    receive do
      msg ->
        send(test_pid, {tag, self(), msg})
        forward_loop(test_pid, tag)
    end
  end

  defp spawn_source, do: spawn_forwarder(:source_received)

  # Returns {pid, ref} of a new fake worker
  defp register_worker do
    pid = spawn_forwarder(:worker_received)
    {:ok, ref} = WorkersRepo.register_worker(pid)
    {pid, ref}
  end

  defp wait_until(fun, attempts \\ 100) do
    cond do
      fun.() -> :ok
      attempts > 0 ->
        Process.sleep(10)
        wait_until(fun, attempts - 1)
      true -> flunk("Condition not met in time")
    end
  end

  defp respond(ref, client_id, message_id, response) do
    WorkersRepo.forward_response(ref, response, client_id, message_id)
  end

  defp busy?(ref), do: Enum.find(:sys.get_state(:workers_repo).workers, &(&1.ref == ref)).busy

  test "default_role/0" do
    assert HiveBrain.default_role() == "default"
  end

  describe "routing" do
    test "each response is delivered to the client that pushed the message" do
      {worker, ref} = register_worker()
      a = client_id()
      b = client_id()
      source_a = spawn_source()
      source_b = spawn_source()
      HiveBrain.register_client(a, source_a)
      HiveBrain.register_client(b, source_b)

      :ok = HiveBrain.push_message("message a", a)
      :ok = HiveBrain.push_message("message b", b)
      assert_receive {:worker_received, ^worker, {:send_message, "message a", ^a, id_a}}
      respond(ref, a, id_a, "response a")
      assert_receive {:worker_received, ^worker, {:send_message, "message b", ^b, id_b}}
      respond(ref, b, id_b, "response b")

      assert_receive {:source_received, ^source_a, {:response, "response a"}}
      assert_receive {:source_received, ^source_b, {:response, "response b"}}
      refute_receive {:source_received, ^source_a, {:response, "response b"}}, 100
    end

    test "a new message replaces the pending one of the same client only" do
      a = client_id()
      b = client_id()

      :ok = HiveBrain.push_message("a1", a)
      :ok = HiveBrain.push_message("b1", b)
      :ok = HiveBrain.push_message("a2", a)

      pending = :sys.get_state(:message_queue).queue |> Enum.map(&{&1.client_id, &1.message}) |> Enum.sort()
      assert pending == Enum.sort([{a, "a2"}, {b, "b1"}])
    end

    test "responses received while the client isn't registered are delivered when it registers" do
      {worker, ref} = register_worker()
      id = client_id()

      :ok = HiveBrain.push_message("hello", id)
      assert_receive {:worker_received, ^worker, {:send_message, "hello", ^id, message_id}}
      respond(ref, id, message_id, "late response")
      assert [%{client_id: ^id, response: "late response"}] = :sys.get_state(:message_queue).queue

      HiveBrain.register_client(id, self())
      assert_receive {:response, "late response"}
      wait_until(fn -> :sys.get_state(:message_queue).queue == [] end)
    end
  end

  describe "workers" do
    test "a worker gets one message at a time and the next one after responding" do
      {worker, ref} = register_worker()
      a = client_id()
      b = client_id()

      :ok = HiveBrain.push_message("a1", a)
      :ok = HiveBrain.push_message("b1", b)

      assert_receive {:worker_received, ^worker, {:send_message, "a1", ^a, id_a}}
      refute_receive {:worker_received, ^worker, {:send_message, "b1", _, _}}, 100
      assert busy?(ref)

      respond(ref, a, id_a, "response")
      assert_receive {:worker_received, ^worker, {:send_message, "b1", ^b, id_b}}
      assert busy?(ref)

      respond(ref, b, id_b, "response")
      refute busy?(ref)
    end

    test "messages pushed while the worker is busy replace the pending one of the same client" do
      {worker, ref} = register_worker()
      a = client_id()

      :ok = HiveBrain.push_message("a1", a)
      assert_receive {:worker_received, ^worker, {:send_message, "a1", ^a, id_a}}
      :ok = HiveBrain.push_message("a2", a)
      :ok = HiveBrain.push_message("a3", a)

      respond(ref, a, id_a, "response")
      assert_receive {:worker_received, ^worker, {:send_message, "a3", ^a, _}}
      refute_receive {:worker_received, ^worker, {:send_message, "a2", _, _}}, 100
    end

    test "messages are distributed between free workers" do
      {worker1, _ref1} = register_worker()
      {worker2, _ref2} = register_worker()

      :ok = HiveBrain.push_message("m1", client_id())
      :ok = HiveBrain.push_message("m2", client_id())

      assert_receive {:worker_received, first, {:send_message, _, _, _}}
      assert_receive {:worker_received, second, {:send_message, _, _, _}}
      assert Enum.sort([first, second]) == Enum.sort([worker1, worker2])
    end

    test "a registering worker takes a pending message" do
      id = client_id()
      :ok = HiveBrain.push_message("pending", id)

      {worker, ref} = register_worker()
      assert_receive {:worker_received, ^worker, {:send_message, "pending", ^id, _}}
      assert busy?(ref)
    end

    test "the message of a disconnected worker is sent to another worker" do
      {worker1, _ref1} = register_worker()
      id = client_id()

      :ok = HiveBrain.push_message("hello", id)
      assert_receive {:worker_received, ^worker1, {:send_message, "hello", ^id, _}}

      {worker2, _ref2} = register_worker()
      Process.exit(worker1, :kill)

      assert_receive {:worker_received, ^worker2, {:send_message, "hello", ^id, _}}
    end
  end

  describe "undelivered responses" do
    defp queued(id), do: Enum.filter(:sys.get_state(:message_queue).queue, &(&1.client_id == id))

    defp age_responses(seconds) do
      :sys.replace_state(:message_queue, fn state -> %{state | queue: Enum.map(state.queue, &(%{&1 | ts: &1.ts - seconds}))} end)
    end


    test "expire after 10 minutes if the client doesn't register again" do
      {worker, ref} = register_worker()
      id = client_id()
      :ok = HiveBrain.push_message("hello", id)
      assert_receive {:worker_received, ^worker, {:send_message, "hello", ^id, message_id}}
      respond(ref, id, message_id, "response")
      assert [%{response: "response"}] = queued(id)

      age_responses(9 * 60)
      send(:message_queue, :expire_responses)
      assert [%{response: "response"}] = queued(id)

      age_responses(2 * 60)
      send(:message_queue, :expire_responses)
      assert queued(id) == []
    end

    test "pending messages without response don't expire" do
      id = client_id()
      :ok = HiveBrain.push_message("hello", id)
      age_responses(60 * 60)
      send(:message_queue, :expire_responses)
      assert [%{message: "hello"}] = queued(id)
    end
  end

  describe "worker connection" do
    # A real worker connected over TLS, as hive_worker does
    defp connect_worker do
      # workers_port of test/support/config.yml
      {:ok, socket} = :ssl.connect(~c"127.0.0.1", 50198, [:binary, packet: 2, active: false, verify: :verify_none], 5000)
      on_exit(fn -> :ssl.close(socket) end)
      wait_until(fn -> length(:sys.get_state(:workers_repo).workers) == 1 end)
      socket
    end


    # Skips the pings
    defp recv_worker_message(socket) do
      {:ok, data} = :ssl.recv(socket, 0, 2000)
      case Poison.decode!(data) do
        %{"action" => "ping"} -> recv_worker_message(socket)
        message -> message
      end
    end


    test "an error from the worker is sent to the client and frees the worker without retrying" do
      socket = connect_worker()
      id = client_id()
      source = spawn_source()
      HiveBrain.register_client(id, source)

      :ok = HiveBrain.push_message("hello", id)
      assert %{"payload" => "hello", "client_id" => ^id, "message_id" => message_id} = recv_worker_message(socket)

      :ok = :ssl.send(socket, Poison.encode!(%{action: "error", reason: "ollama_status_500", client_id: id, message_id: message_id}))
      assert_receive {:source_received, ^source, {:response, %{"error" => "ollama_status_500"}}}

      wait_until(fn -> Enum.all?(:sys.get_state(:workers_repo).workers, &(&1.busy == false)) end)
      assert :sys.get_state(:message_queue).queue == []

      # The worker gets the next message
      :ok = HiveBrain.push_message("next", id)
      assert %{"payload" => "next"} = recv_worker_message(socket)
    end
  end
end
