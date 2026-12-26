-- JXTrading core schema (Milestone 1)
--
-- Scope: identity, Deriv broker connections, risk limits, order lifecycle,
-- and an append-only audit trail. Every table has row-level security
-- enabled from creation. Nothing in this migration talks to Deriv or
-- places trades; it only lays down the data model later milestones build on.
--
-- Security model:
--   * `profiles`, `risk_profiles`      -> owner can read and update their own row.
--   * `broker_accounts`                -> owner can only READ their own row.
--                                          All writes happen server-side via the
--                                          service_role key (OAuth callback, token
--                                          refresh), never from the browser.
--   * `broker_account_secrets`         -> no policies at all for anon/authenticated.
--                                          RLS + zero policies = zero access for
--                                          those roles, by construction, regardless
--                                          of table grants. Only service_role
--                                          (BYPASSRLS) can reach it. The encrypted
--                                          token never has a client-reachable path.
--   * `orders`                         -> owner can only READ their own rows.
--                                          All writes happen through the single
--                                          validated execution service (service_role).
--   * `audit_logs`                     -> owner can only READ their own rows.
--                                          Append-only from server-side code.
--
-- Encryption note: `broker_account_secrets.access_token_ciphertext` is
-- encrypted in application code with AES-256-GCM (ENCRYPTION_KEY, server-side
-- env var only) before it ever reaches Postgres. Postgres never holds the key
-- and never sees plaintext. See apps/worker and the OAuth callback (Milestone 2)
-- for the encrypt/decrypt implementation.

-- ========================================================================
-- Helpers
-- ========================================================================

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

comment on function public.set_updated_at() is
  'Trigger helper: stamps updated_at = now() on every UPDATE.';

-- ========================================================================
-- profiles  (1:1 with auth.users)
-- ========================================================================

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is 'Public-facing profile data, one row per auth user.';

alter table public.profiles enable row level security;

drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own"
  on public.profiles for select
  to authenticated
  using (id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
  on public.profiles for update
  to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

drop trigger if exists set_profiles_updated_at on public.profiles;
create trigger set_profiles_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- Auto-create a profile row whenever a new auth user is created.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, new.raw_user_meta_data ->> 'display_name')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ========================================================================
-- broker_accounts  (Deriv-connected accounts; metadata only, no secrets)
-- ========================================================================

create table if not exists public.broker_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  deriv_loginid text not null,
  deriv_user_id bigint,
  is_virtual boolean not null,
  currency text not null,
  scopes text[] not null default '{}',
  status text not null default 'active'
    check (status in ('active', 'revoked', 'error')),
  -- Hard safeguard: this platform does not execute on real-money accounts
  -- yet. Defense in depth alongside the application-level gate.
  live_trading_enabled boolean not null default false
    check (live_trading_enabled = false),
  connected_at timestamptz not null default now(),
  last_authorized_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, deriv_loginid)
);

comment on table public.broker_accounts is
  'Deriv accounts a user has authorized, metadata only. No tokens live here.';

create index if not exists broker_accounts_user_id_idx on public.broker_accounts (user_id);

alter table public.broker_accounts enable row level security;

drop policy if exists "broker_accounts_select_own" on public.broker_accounts;
create policy "broker_accounts_select_own"
  on public.broker_accounts for select
  to authenticated
  using (user_id = auth.uid());

-- Intentionally no insert/update/delete policy for anon/authenticated:
-- only the OAuth callback and token-refresh server code (service_role,
-- which bypasses RLS) may write to this table.

drop trigger if exists set_broker_accounts_updated_at on public.broker_accounts;
create trigger set_broker_accounts_updated_at
  before update on public.broker_accounts
  for each row execute function public.set_updated_at();

-- ========================================================================
-- broker_account_secrets  (encrypted tokens; server-only, no exceptions)
-- ========================================================================

create table if not exists public.broker_account_secrets (
  broker_account_id uuid primary key
    references public.broker_accounts (id) on delete cascade,
  access_token_ciphertext text not null,
  token_version smallint not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.broker_account_secrets is
  'Encrypted Deriv API tokens. RLS is enabled with zero policies: no anon '
  'or authenticated access is possible under any grant. Only service_role '
  '(BYPASSRLS) can read or write this table.';

alter table public.broker_account_secrets enable row level security;

drop trigger if exists set_broker_account_secrets_updated_at on public.broker_account_secrets;
create trigger set_broker_account_secrets_updated_at
  before update on public.broker_account_secrets
  for each row execute function public.set_updated_at();

-- ========================================================================
-- risk_profiles  (per-user risk limits and kill switch)
-- ========================================================================

create table if not exists public.risk_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users (id) on delete cascade,
  max_risk_per_trade_pct numeric(5, 2) not null default 1.0
    check (max_risk_per_trade_pct > 0 and max_risk_per_trade_pct <= 100),
  max_daily_loss_pct numeric(5, 2) not null default 3.0
    check (max_daily_loss_pct > 0 and max_daily_loss_pct <= 100),
  max_open_positions smallint not null default 1
    check (max_open_positions >= 0),
  kill_switch_engaged boolean not null default false,
  kill_switch_engaged_at timestamptz,
  kill_switch_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.risk_profiles is
  'Per-user risk limits and the manual/automatic kill switch state.';

alter table public.risk_profiles enable row level security;

drop policy if exists "risk_profiles_select_own" on public.risk_profiles;
create policy "risk_profiles_select_own"
  on public.risk_profiles for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "risk_profiles_insert_own" on public.risk_profiles;
create policy "risk_profiles_insert_own"
  on public.risk_profiles for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "risk_profiles_update_own" on public.risk_profiles;
create policy "risk_profiles_update_own"
  on public.risk_profiles for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop trigger if exists set_risk_profiles_updated_at on public.risk_profiles;
create trigger set_risk_profiles_updated_at
  before update on public.risk_profiles
  for each row execute function public.set_updated_at();

-- ========================================================================
-- orders  (proposal -> buy -> open -> settlement lifecycle)
-- ========================================================================

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  broker_account_id uuid not null references public.broker_accounts (id) on delete cascade,
  idempotency_key text not null,
  is_virtual boolean not null,
  symbol text not null,
  contract_type text not null,
  currency text not null,
  stake numeric(18, 2) not null check (stake > 0),
  duration integer,
  duration_unit text,
  proposal_id text,
  proposal_payload jsonb,
  deriv_contract_id bigint,
  status text not null default 'pending_proposal'
    check (status in (
      'pending_proposal', 'proposal_ready', 'pending_buy', 'bought',
      'open', 'won', 'lost', 'sold', 'error', 'cancelled'
    )),
  buy_price numeric(18, 2),
  payout numeric(18, 2),
  profit numeric(18, 2),
  error_message text,
  opened_at timestamptz,
  settled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, idempotency_key)
);

comment on table public.orders is
  'One row per trade attempt/contract, from proposal through settlement. '
  'All writes go through the single server-side execution service.';

create index if not exists orders_user_id_idx on public.orders (user_id);
create index if not exists orders_broker_account_id_idx on public.orders (broker_account_id);
create index if not exists orders_status_idx on public.orders (status);

alter table public.orders enable row level security;

drop policy if exists "orders_select_own" on public.orders;
create policy "orders_select_own"
  on public.orders for select
  to authenticated
  using (user_id = auth.uid());

-- Intentionally no insert/update/delete policy for anon/authenticated:
-- order mutation is exclusively the execution service's job (service_role).

drop trigger if exists set_orders_updated_at on public.orders;
create trigger set_orders_updated_at
  before update on public.orders
  for each row execute function public.set_updated_at();

-- ========================================================================
-- audit_logs  (append-only)
-- ========================================================================

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  actor text not null default 'user' check (actor in ('user', 'system', 'worker')),
  action text not null,
  resource_type text,
  resource_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

comment on table public.audit_logs is
  'Append-only audit trail. No update/delete policy exists for any '
  'RLS-subject role, by design.';

create index if not exists audit_logs_user_id_idx on public.audit_logs (user_id);
create index if not exists audit_logs_created_at_idx on public.audit_logs (created_at desc);

alter table public.audit_logs enable row level security;

drop policy if exists "audit_logs_select_own" on public.audit_logs;
create policy "audit_logs_select_own"
  on public.audit_logs for select
  to authenticated
  using (user_id = auth.uid());

-- Intentionally no insert/update/delete policy for anon/authenticated:
-- only server-side code (service_role) appends audit rows.
