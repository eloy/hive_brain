defmodule HiveBrain.Router do
  use Plug.Router

  # plug Plug.Logger, log: :debug
  # plug :authenticate
  plug :match
  plug Plug.Parsers, parsers: [:json], pass:  ["application/json"], json_decoder: Poison
  plug :dispatch

  def dispatch do
    [
      {:_, [
          {"/ws/[...]", HiveBrain.WebSocketHandler, []},
          {:_, Plug.Cowboy.Handler, {__MODULE__, []}}
        ]}
    ]
  end

  def worker do
    if Application.get_env(:hive_brain, :ssl_enabled) do
      https_worker()
    else
      http_worker()
    end
  end

  defp https_worker do
    cert_file = Application.get_env(:hive_brain, :ssl_cert_file)
    key_file = Application.get_env(:hive_brain, :ssl_key_file)
    dhparam_file = Application.get_env(:hive_brain, :dhparam_file)
    port = Application.get_env(:hive_brain, :http_port)

    IO.puts "Starting http server [SSL_ON] on port #{port}"

    options = [dispatch: __MODULE__.dispatch, port: port, certfile: cert_file, keyfile: key_file, dhfile: dhparam_file]
    Plug.Cowboy.child_spec(scheme: :https, plug: __MODULE__, options: options)
  end


  defp http_worker do
    port = Application.get_env(:hive_brain, :http_port)
    IO.puts "Starting http server [SSL_OFF] on port #{port}"
    options = [dispatch: __MODULE__.dispatch, port: port]
    Plug.Cowboy.child_spec(scheme: :http, plug: __MODULE__, options: options)
  end

  match _ do
    send_resp(conn, 200, "Hello from plug")
  end

  def json(conn, body) do
    json = Poison.encode! body
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(200, json)
  end


end
