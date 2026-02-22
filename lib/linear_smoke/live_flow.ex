defmodule LinearSmoke.LiveFlow do
  @moduledoc """
  Runs a destructive live smoke scenario against Linear and archives created issues.
  """

  @type summary :: %{
          team_id: String.t() | nil,
          workflow_state_ids: [String.t()],
          issue_ids: [String.t()],
          issue_identifiers: [String.t()],
          cleanup: %{
            archived_issue_ids: [String.t()],
            errors: [term()]
          }
        }

  @type run_result :: {:ok, summary()} | {:error, term(), summary()}

  @type run_opts :: [
          token: String.t(),
          team_id: String.t(),
          from_state_id: String.t() | nil,
          to_state_id: String.t() | nil,
          issue_count: pos_integer(),
          issue_title_prefix: String.t(),
          run_id: String.t(),
          api: module(),
          io: (String.t() -> any())
        ]

  @default_issue_count 3
  @default_issue_prefix "ex-linear-smoke"

  @spec run(run_opts()) :: run_result()
  def run(opts \\ []) when is_list(opts) do
    io = Keyword.get(opts, :io, &IO.puts/1)

    case fetch_required(opts, :token, ["LINEAR_API_KEY", "LINEAR_TOKEN"]) do
      {:ok, token} ->
        case fetch_required(opts, :team_id, ["LINEAR_TEAM_ID"]) do
          {:ok, team_id} ->
            ctx = %{
              token: token,
              team_id: team_id,
              from_state_id: fetch_optional(opts, :from_state_id, "LINEAR_FROM_STATE_ID"),
              to_state_id: fetch_optional(opts, :to_state_id, "LINEAR_TO_STATE_ID"),
              issue_count: Keyword.get(opts, :issue_count, @default_issue_count),
              issue_title_prefix: Keyword.get(opts, :issue_title_prefix, @default_issue_prefix),
              run_id:
                Keyword.get(opts, :run_id, Integer.to_string(System.system_time(:millisecond))),
              api: Keyword.get(opts, :api, __MODULE__.Api),
              io: io
            }

            execute(ctx)

          {:error, reason} ->
            {:error, reason, empty_summary()}
        end

      {:error, reason} ->
        {:error, reason, empty_summary()}
    end
  end

  defp execute(ctx) do
    state = %{
      team_id: ctx.team_id,
      workflow_state_ids: [],
      issue_ids: [],
      issue_identifiers: [],
      issue_title_prefixes: [],
      cleanup: %{archived_issue_ids: [], errors: []}
    }

    {result, state} = run_scenario(ctx, state)
    state = cleanup(ctx, state)
    summary = to_summary(state)

    case result do
      :ok -> {:ok, summary}
      {:error, reason} -> {:error, reason, summary}
    end
  end

  defp run_scenario(ctx, state) do
    with {:ok, workflow_states} <- list_workflow_states(ctx),
         {:ok, from_state_id, to_state_id} <- pick_transition_states(ctx, workflow_states) do
      case create_issues(ctx, state) do
        {:ok, created_state} ->
          with :ok <- move_issues(ctx, created_state.issue_ids, from_state_id, to_state_id),
               :ok <-
                 verify_issues(ctx, created_state.issue_ids, created_state.issue_title_prefixes) do
            {:ok, %{created_state | workflow_state_ids: [from_state_id, to_state_id]}}
          else
            {:error, reason} -> {{:error, reason}, created_state}
          end

        {:error, reason} ->
          {{:error, reason}, state}
      end
    else
      {:error, reason} -> {{:error, reason}, state}
    end
  end

  defp list_workflow_states(ctx) do
    ctx.io.("Listing workflow states for team #{ctx.team_id}")

    case ctx.api.list_workflow_states(ctx.token, ctx.team_id) do
      {:ok, states} when is_list(states) -> {:ok, states}
      {:error, reason} -> {:error, {:list_workflow_states_failed, reason}}
      other -> {:error, {:unexpected_workflow_states_response, other}}
    end
  end

  defp pick_transition_states(ctx, states) do
    state_ids =
      states
      |> Enum.map(&extract_id/1)
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()

    from_state_id = ctx.from_state_id || Enum.at(state_ids, 0)
    to_state_id = ctx.to_state_id || Enum.find(state_ids, &(&1 != from_state_id))

    if is_binary(from_state_id) and from_state_id != "" and is_binary(to_state_id) and
         to_state_id != "" do
      {:ok, from_state_id, to_state_id}
    else
      {:error, {:missing_transition_states, state_ids, ctx.from_state_id, ctx.to_state_id}}
    end
  end

  defp create_issues(ctx, state) do
    issue_names =
      1..ctx.issue_count
      |> Enum.map(&"#{ctx.issue_title_prefix}-#{ctx.run_id}-#{&1}")

    ctx.io.("Creating #{length(issue_names)} issues")

    Enum.reduce_while(issue_names, {:ok, state}, fn issue_name, {:ok, current_state} ->
      case ctx.api.create_issue(ctx.token, ctx.team_id, issue_name) do
        {:ok, issue} ->
          case extract_id(issue) do
            id when is_binary(id) ->
              updated_state = %{
                current_state
                | issue_ids: current_state.issue_ids ++ [id],
                  issue_identifiers:
                    current_state.issue_identifiers ++ [extract_identifier(issue)],
                  issue_title_prefixes: [
                    issue_name | Map.get(current_state, :issue_title_prefixes, [])
                  ]
              }

              {:cont, {:ok, updated_state}}

            _ ->
              {:halt, {:error, {:missing_issue_id, issue}}}
          end

        {:error, reason} ->
          {:halt, {:error, {:create_issue_failed, reason}}}

        other ->
          {:halt, {:error, {:unexpected_create_issue_response, other}}}
      end
    end)
    |> case do
      {:ok, current_state} ->
        {:ok,
         %{current_state | issue_title_prefixes: Enum.reverse(current_state.issue_title_prefixes)}}

      error ->
        error
    end
  end

  defp move_issues(_ctx, [], _from_state_id, _to_state_id), do: :ok

  defp move_issues(ctx, issue_ids, from_state_id, to_state_id) do
    with :ok <- move_all_to_state(ctx, issue_ids, from_state_id),
         :ok <- move_one_to_state(ctx, hd(issue_ids), to_state_id) do
      :ok
    end
  end

  defp move_all_to_state(ctx, issue_ids, state_id) do
    Enum.reduce_while(issue_ids, :ok, fn issue_id, :ok ->
      move_one_to_state(ctx, issue_id, state_id)
      |> case do
        :ok -> {:cont, :ok}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp move_one_to_state(ctx, issue_id, state_id) do
    case ctx.api.update_issue_state(ctx.token, issue_id, state_id) do
      :ok -> :ok
      {:error, reason} -> {:error, {:move_issue_failed, issue_id, state_id, reason}}
      other -> {:error, {:unexpected_move_issue_response, issue_id, state_id, other}}
    end
  end

  defp verify_issues(ctx, issue_ids, issue_names) do
    with :ok <- verify_issue_gets(ctx, issue_ids),
         :ok <- verify_issue_list(ctx, issue_ids),
         :ok <- maybe_verify_issue_search(ctx, issue_names) do
      :ok
    end
  end

  defp verify_issue_gets(ctx, issue_ids) do
    Enum.reduce_while(issue_ids, :ok, fn issue_id, :ok ->
      case ctx.api.get_issue(ctx.token, issue_id) do
        {:ok, issue} ->
          if extract_id(issue) == issue_id do
            {:cont, :ok}
          else
            {:halt, {:error, {:verify_get_issue_mismatch, issue_id, issue}}}
          end

        {:error, reason} ->
          {:halt, {:error, {:verify_get_issue_failed, issue_id, reason}}}

        other ->
          {:halt, {:error, {:verify_get_issue_unexpected_response, issue_id, other}}}
      end
    end)
  end

  defp verify_issue_list(ctx, issue_ids) do
    case ctx.api.list_issues(ctx.token, ctx.team_id) do
      {:ok, issues} when is_list(issues) ->
        listed_ids =
          issues |> Enum.map(&extract_id/1) |> Enum.filter(&is_binary/1) |> MapSet.new()

        expected_ids = MapSet.new(issue_ids)

        if MapSet.subset?(expected_ids, listed_ids) do
          :ok
        else
          {:error, {:verify_list_missing_issues, issue_ids, MapSet.to_list(listed_ids)}}
        end

      {:error, reason} ->
        {:error, {:verify_list_issues_failed, reason}}

      other ->
        {:error, {:verify_list_issues_unexpected_response, other}}
    end
  end

  defp maybe_verify_issue_search(ctx, [first_issue_name | _]) do
    if function_exported?(ctx.api, :search_issues, 2) do
      case ctx.api.search_issues(ctx.token, first_issue_name) do
        {:ok, _issues} -> :ok
        {:error, reason} -> {:error, {:verify_search_issues_failed, reason}}
        other -> {:error, {:verify_search_issues_unexpected_response, other}}
      end
    else
      :ok
    end
  end

  defp maybe_verify_issue_search(_ctx, []), do: :ok

  defp cleanup(ctx, state) do
    {archived_issue_ids, errors} =
      Enum.reduce(Enum.reverse(state.issue_ids), {[], []}, fn issue_id,
                                                              {archived, current_errors} ->
        case ctx.api.archive_issue(ctx.token, issue_id) do
          :ok ->
            {[issue_id | archived], current_errors}

          {:error, reason} ->
            {archived, [{:archive_issue_failed, issue_id, reason} | current_errors]}

          other ->
            {archived, [{:archive_issue_unexpected_response, issue_id, other} | current_errors]}
        end
      end)

    cleanup = %{
      archived_issue_ids: Enum.reverse(archived_issue_ids),
      errors: Enum.reverse(errors)
    }

    %{state | cleanup: cleanup}
  end

  defp to_summary(state) do
    %{
      team_id: state.team_id,
      workflow_state_ids: state.workflow_state_ids,
      issue_ids: state.issue_ids,
      issue_identifiers: state.issue_identifiers,
      cleanup: state.cleanup
    }
  end

  defp empty_summary do
    %{
      team_id: nil,
      workflow_state_ids: [],
      issue_ids: [],
      issue_identifiers: [],
      cleanup: %{archived_issue_ids: [], errors: []}
    }
  end

  defp fetch_required(opts, key, env_keys) do
    value =
      Keyword.get(opts, key) ||
        Enum.find_value(env_keys, fn env_key -> System.get_env(env_key) end)

    if is_binary(value) and value != "" do
      {:ok, value}
    else
      {:error, {:missing_required_option, key, env_keys}}
    end
  end

  defp fetch_optional(opts, key, env_key) do
    case Keyword.get(opts, key) || System.get_env(env_key) do
      value when is_binary(value) and value != "" -> value
      _ -> nil
    end
  end

  defp extract_id(%{id: id}) when is_binary(id), do: id
  defp extract_id(%{"id" => id}) when is_binary(id), do: id
  defp extract_id(%{gid: gid}) when is_binary(gid), do: gid
  defp extract_id(%{"gid" => gid}) when is_binary(gid), do: gid
  defp extract_id(_), do: nil

  defp extract_identifier(%{identifier: identifier}) when is_binary(identifier), do: identifier

  defp extract_identifier(%{"identifier" => identifier}) when is_binary(identifier),
    do: identifier

  defp extract_identifier(_), do: ""

  defmodule Api do
    @moduledoc false

    def list_workflow_states(token, team_id) do
      client = ExLinear.client(token)

      case ExLinear.WorkflowStates.list(client, team_id) do
        {:ok, states} -> {:ok, states}
        {:error, reason} -> {:error, reason}
      end
    end

    def create_issue(token, team_id, title) do
      client = ExLinear.client(token)

      case ExLinear.Issues.create(client, %{team_id: team_id, title: title}) do
        {:ok, nil} -> {:error, :issue_create_returned_nil}
        {:ok, issue} -> {:ok, issue}
        {:error, reason} -> {:error, reason}
      end
    end

    def update_issue_state(token, issue_id, state_id) do
      client = ExLinear.client(token)

      case ExLinear.Issues.update(client, issue_id, %{state_id: state_id}) do
        {:ok, nil} -> {:error, :issue_update_returned_nil}
        {:ok, _issue} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end

    def get_issue(token, issue_id) do
      client = ExLinear.client(token)

      case ExLinear.Issues.get(client, issue_id) do
        {:ok, nil} -> {:error, :issue_not_found}
        {:ok, issue} -> {:ok, issue}
        {:error, reason} -> {:error, reason}
      end
    end

    def list_issues(token, team_id) do
      client = ExLinear.client(token)

      case ExLinear.Issues.list(client, team_id) do
        {:ok, issues} -> {:ok, issues}
        {:error, reason} -> {:error, reason}
      end
    end

    def search_issues(token, query) do
      client = ExLinear.client(token)

      case ExLinear.Issues.search(client, query) do
        {:ok, issues} -> {:ok, issues}
        {:error, reason} -> {:error, reason}
      end
    end

    def archive_issue(token, issue_id) do
      client = ExLinear.client(token)

      case ExLinear.Issues.archive(client, issue_id) do
        {:ok, nil} -> {:error, :issue_archive_returned_nil}
        {:ok, _issue} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end
end
