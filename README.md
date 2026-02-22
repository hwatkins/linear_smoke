# Linear Smoke

Consumer-side smoke app for `ex_linear`.

This project is wired to the local finished library in `../ex_linear` and
provides both:

- `mix smoke` for non-live deterministic flow checks
- `mix smoke.live` for destructive live lifecycle validation against Linear

## Dependency under test

`mix.exs` points at the local sibling repo:

```elixir
{:ex_linear, path: "../ex_linear"}
```

## WARNING (Production Safety)

`mix smoke.live` is **destructive**. It performs real write operations:

1. Creates multiple issues
2. Moves those issues between workflow states
3. Lists and fetches created issues to verify lifecycle behavior
4. Archives all created issues during cleanup

Use a dedicated sandbox team and test token. Do not run this against production
issues or workflows you care about.

Cleanup is always attempted, but no smoke script can guarantee cleanup if the
remote API is unavailable or permissions/rate limits block archival.

## Required live inputs

- `LINEAR_API_KEY` (or `LINEAR_TOKEN`)
- `LINEAR_TEAM_ID`

Optional (for explicit transition control):

- `LINEAR_FROM_STATE_ID`
- `LINEAR_TO_STATE_ID`

You can pass values with env vars or CLI flags.

## Run

```bash
mix deps.get
mix test
mix smoke
```

## Live smoke (destructive)

Environment-variable form:

```bash
LINEAR_API_KEY=your_token \
LINEAR_TEAM_ID=your_team_id \
mix smoke.live
```

CLI-argument form:

```bash
mix smoke.live \
  --token your_token \
  --team-id your_team_id \
  --issue-count 5 \
  --issue-title-prefix ex-linear-prod-smoke \
  --from-state-id optional_state_id \
  --to-state-id optional_state_id
```

If the scenario fails, the task prints the failure reason and cleanup summary
(archived issue IDs and cleanup errors).
