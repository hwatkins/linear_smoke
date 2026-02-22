defmodule Mix.Tasks.Smoke do
  use Mix.Task

  @shortdoc "Runs Linear library smoke coverage checks"

  @moduledoc """
  Runs the Linear smoke suite and prints a summary.

      mix smoke
  """

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    summary = LinearSmoke.run()

    Mix.shell().info("Smoke cases: #{summary.successes}/#{summary.total} passed")

    if summary.failures == [] do
      Mix.shell().info("All smoke checks passed.")
    else
      Mix.shell().error("Smoke check failures:")

      Enum.each(summary.failures, fn failure ->
        Mix.shell().error("  #{inspect(failure)}")
      end)

      Mix.raise("smoke suite failed")
    end
  end
end
