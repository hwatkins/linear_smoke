defmodule LinearSmoke.Smoke do
  @moduledoc """
  Runs a non-live smoke scenario by executing the live flow against a fake API.
  """

  @type smoke_summary :: %{
          total: non_neg_integer(),
          successes: non_neg_integer(),
          failures: [term()],
          details: LinearSmoke.LiveFlow.summary() | nil
        }

  @doc """
  Runs the smoke suite against a fake API implementation.
  """
  @spec run() :: smoke_summary()
  def run do
    case LinearSmoke.LiveFlow.run(
           token: "smoke-token",
           team_id: "team-1",
           issue_count: 3,
           issue_title_prefix: "smoke-issue",
           run_id: "run",
           api: __MODULE__.FakeApi,
           io: fn _ -> :ok end
         ) do
      {:ok, summary} ->
        %{total: 1, successes: 1, failures: [], details: summary}

      {:error, reason, summary} ->
        %{total: 1, successes: 0, failures: [reason], details: summary}
    end
  end

  defmodule FakeApi do
    @moduledoc false

    def list_workflow_states(_token, _team_id) do
      {:ok,
       [
         %{"id" => "state-backlog", "name" => "Backlog", "type" => "unstarted"},
         %{"id" => "state-started", "name" => "In Progress", "type" => "started"}
       ]}
    end

    def create_issue(_token, _team_id, title) do
      issue_id = slug(title)
      {:ok, %{"id" => issue_id, "identifier" => "SMOKE-#{suffix(issue_id)}", "title" => title}}
    end

    def update_issue_state(_token, _issue_id, _state_id), do: :ok

    def get_issue(_token, issue_id) do
      {:ok, %{"id" => issue_id, "identifier" => "SMOKE-#{suffix(issue_id)}"}}
    end

    def list_issues(_token, _team_id) do
      {:ok,
       [
         %{"id" => "smoke-issue-run-1"},
         %{"id" => "smoke-issue-run-2"},
         %{"id" => "smoke-issue-run-3"}
       ]}
    end

    def search_issues(_token, _query), do: {:ok, [%{"id" => "smoke-issue-run-1"}]}

    def archive_issue(_token, _issue_id), do: :ok

    defp slug(value) do
      value
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")
    end

    defp suffix(issue_id) do
      issue_id
      |> :erlang.phash2(900)
      |> Kernel.+(100)
      |> Integer.to_string()
    end
  end
end
