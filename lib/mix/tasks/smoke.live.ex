defmodule Mix.Tasks.Smoke.Live do
  use Mix.Task

  @shortdoc "Runs destructive live lifecycle checks against Linear with cleanup"

  @moduledoc """
  Runs a destructive lifecycle smoke pass against live Linear APIs.

      LINEAR_API_KEY=... LINEAR_TEAM_ID=... mix smoke.live

  You can also pass values as CLI options:

      mix smoke.live --token ... --team-id ... [--issue-count 5]
  """

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    opts = parse_args(args)

    Mix.shell().info("WARNING: smoke.live creates, updates, and archives real Linear issues.")
    Mix.shell().info("WARNING: use a dedicated sandbox team, not production workflows.")

    case LinearSmoke.run_live(Keyword.put(opts, :io, &Mix.shell().info/1)) do
      {:ok, summary} ->
        Mix.shell().info("PASS live lifecycle smoke")
        Mix.shell().info("Team: #{summary.team_id}")
        Mix.shell().info("Workflow states used: #{Enum.join(summary.workflow_state_ids, ", ")}")
        Mix.shell().info("Created issues: #{Enum.join(summary.issue_ids, ", ")}")

        Mix.shell().info(
          "Archived issues: #{Enum.join(summary.cleanup.archived_issue_ids, ", ")}"
        )

        Mix.shell().info("Live smoke checks passed.")

      {:error, reason, summary} ->
        Mix.shell().error("FAIL live lifecycle smoke -> #{inspect(reason)}")
        Mix.shell().error("Team: #{inspect(summary.team_id)}")
        Mix.shell().error("Workflow states: #{inspect(summary.workflow_state_ids)}")
        Mix.shell().error("Created issues: #{inspect(summary.issue_ids)}")
        Mix.shell().error("Cleanup: #{inspect(summary.cleanup)}")
        Mix.raise("live smoke failed")
    end
  end

  defp parse_args(args) do
    {opts, _rest, _invalid} =
      OptionParser.parse(args,
        strict: [
          token: :string,
          team_id: :string,
          from_state_id: :string,
          to_state_id: :string,
          issue_count: :integer,
          issue_title_prefix: :string
        ]
      )

    opts
  end
end
