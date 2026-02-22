defmodule LinearSmokeTest do
  use ExUnit.Case

  test "run/0 executes fake smoke suite without failures" do
    summary = LinearSmoke.Smoke.run()

    assert summary.total == 1
    assert summary.failures == []
    assert summary.successes == summary.total
    assert summary.details.team_id == "team-1"
    assert length(summary.details.workflow_state_ids) == 2
    assert length(summary.details.issue_ids) == 3
    assert summary.details.cleanup.errors == []
    assert length(summary.details.cleanup.archived_issue_ids) == 3
  end

  test "run_live/1 returns missing option errors when token/team are absent" do
    assert {:error, {:missing_required_option, :token, _}, _} =
             LinearSmoke.run_live(
               token: "",
               team_id: "team-1",
               api: LinearSmoke.Smoke.FakeApi,
               io: fn _ -> :ok end
             )

    assert {:error, {:missing_required_option, :team_id, _}, _} =
             LinearSmoke.run_live(
               token: "token",
               team_id: "",
               api: LinearSmoke.Smoke.FakeApi,
               io: fn _ -> :ok end
             )
  end

  test "run_live/1 attempts cleanup when lifecycle step fails" do
    api = __MODULE__.FailingApi

    assert {:error, {:move_issue_failed, "issue-1", "state-a", :forced_failure}, summary} =
             LinearSmoke.run_live(
               token: "token",
               team_id: "team-1",
               issue_count: 1,
               from_state_id: "state-a",
               to_state_id: "state-b",
               api: api,
               io: fn _ -> :ok end
             )

    assert summary.team_id == "team-1"
    assert summary.issue_ids == ["issue-1"]
    assert summary.cleanup.archived_issue_ids == ["issue-1"]
    assert summary.cleanup.errors == []
  end

  defmodule FailingApi do
    def list_workflow_states(_token, _team_id),
      do: {:ok, [%{"id" => "state-a"}, %{"id" => "state-b"}]}

    def create_issue(_token, _team_id, _title),
      do: {:ok, %{"id" => "issue-1", "identifier" => "LNR-1"}}

    def update_issue_state(_token, _issue_id, _state_id), do: {:error, :forced_failure}
    def get_issue(_token, _issue_id), do: {:ok, %{"id" => "issue-1"}}
    def list_issues(_token, _team_id), do: {:ok, [%{"id" => "issue-1"}]}
    def search_issues(_token, _query), do: {:ok, [%{"id" => "issue-1"}]}
    def archive_issue(_token, _issue_id), do: :ok
  end
end
