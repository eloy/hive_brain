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
      extra_applications: [:logger, :ssl, :lager, :poison],
      mod: {HiveBrain.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:lager, github: "basho/lager", override: true},
      {:exlager, github: "khia/exlager"},
      {:poison, "~> 6.0"},
      {:yaml_elixir, "~> 2.9"}
    ]
  end
end
