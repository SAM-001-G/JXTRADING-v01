# JXTrading v01

A modular Deriv trading platform with a Vercel-hosted web application and a persistent Railway execution worker.

## Architecture
- `apps/web`: React + TypeScript frontend.
- `apps/worker`: persistent Node.js service for future cloud execution.
- `packages/contracts`: shared API contracts.
- `supabase/migrations`: version-controlled database changes.

## Local development
Requires Node.js 20+ and pnpm.

```bash
pnpm install
pnpm dev
```

Copy `.env.example` to `.env` and supply credentials only in local environment or deployment secret stores. Never commit secrets.

## Safety
The worker currently exposes health/readiness endpoints only. No live trading or credential storage is enabled until authentication, token encryption, risk controls, idempotency, execution recovery, audit logging, and emergency-stop behaviour are implemented and tested.

Use Deriv demo accounts for integration testing before any real-account use.
