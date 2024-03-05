defmodule HiveBrain.MixProject do
  use Mix.Project

  def project do
    [
      app: :hive_brain,
      version: "0.1.0",
      elixir: "~> 1.12",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :ssl, :lager, :cowboy, :plug, :poison, :edeliver],
      mod: {HiveBrain.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:lager, github: "basho/lager", override: true},
      {:exlager, github: "khia/exlager"},
      {:cowboy, "~> 2.6"},
      {:plug, "~> 1.8"},
      {:plug_cowboy, "~> 2.1"},
      {:poison, "~> 3.1"},
      {:poolboy, "~> 1.5.1"},
      {:edeliver, "~> 1.9.2"},
      {:distillery, "~> 2.1.1", warn_missing: false}    ]
  end
end
