# JXTrading v01 build plan

## Foundation
- React + TypeScript web workspace
- Independent persistent Node worker with health/readiness endpoints
- Shared typed contracts
- Vercel and Railway deployment entry points

## Next implementation phases
1. ✅ Supabase schema, RLS policies, profiles and broker-account model.
   See `supabase/migrations/20261226092246_core_schema.sql`. Verified
   locally against real Postgres (`supabase/tests/run_rls_tests.sh`);
   **not yet applied to any live Supabase project** — pending project
   confirmation.
2. Deriv OAuth and WebSocket client with server-side token handling.
3. Shared order/execution engine, idempotency and audit trail.
4. Risk engine, per-user limits, kill switch and worker recovery.
5. Trading modules: manual trader, bot builder, analysis, charts, bulk trader, copy trader, risk calculator and scanner.
6. Demo-account integration tests, security review, deployment and production checks.

## Non-negotiable safeguards
- No credentials in client bundles or Git.
- No live trading before explicit account authorization and risk configuration.
- All order placement through one validated execution service.
- Clear execution state, logs, stop control and failure recovery.
- Historical statistics are descriptive, not guaranteed predictions.
