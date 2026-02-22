defmodule LinearSmoke do
  @moduledoc """
  Entrypoints for running smoke checks against the Linear client.
  """

  @doc """
  Runs the full smoke suite.
  """
  @spec run() :: LinearSmoke.Smoke.smoke_summary()
  defdelegate run(), to: LinearSmoke.Smoke

  @doc """
  Runs the destructive live flow and returns outcome + cleanup summary.
  """
  @spec run_live(keyword()) :: LinearSmoke.LiveFlow.run_result()
  defdelegate run_live(opts \\ []), to: LinearSmoke.LiveFlow, as: :run
end
