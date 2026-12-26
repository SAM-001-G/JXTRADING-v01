# Supabase migrations

- `20261226092246_core_schema.sql` — Milestone 1: `profiles`, `broker_accounts`
  (+ `broker_account_secrets`, split out so client-reachable roles have zero
  path to the encrypted token), `risk_profiles`, `orders`, `audit_logs`. RLS
  is enabled on every table from creation.

**This migration has not been applied to any live Supabase project yet.**
It has been verified locally (see `supabase/tests/`) against a real
Postgres 16 engine with a stand-in `auth` schema and the `anon` /
`authenticated` / `service_role` roles, confirming row isolation, the
server-only write policy on sensitive tables, idempotency, and the
`live_trading_enabled` hard safeguard. Apply it to the real project with
`supabase db push` (or the Supabase MCP `apply_migration` tool) only after
confirming which project is the right target — never against a project
you haven't explicitly confirmed.

Before applying to the real project: double-check the schema against
whatever already exists there (this account's Supabase project may be
shared with other apps), confirm the project is unpaused, and re-run
`supabase/tests/run_rls_tests.sh` after any change.

Never put the service-role key in browser code.

## Local testing

```
supabase/tests/run_rls_tests.sh
```

Spins up a throwaway `jxtrading_rls_test` database on the local Postgres
server, applies every migration in this folder plus a stand-in `auth`
schema, seeds two fake users, and exercises RLS as `anon`, each user, and
`service_role`. Drops the test database when done. Requires a local
`psql` with a running Postgres server (`service postgresql start`).
