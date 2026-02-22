defmodule LinearSmoke.MixProject do
  use Mix.Project

  def project do
    [
      app: :linear_smoke,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp deps do
    [
      {:ex_linear, path: "../ex_linear"}
    ]
  end
end
