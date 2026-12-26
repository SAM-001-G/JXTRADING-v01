// Hand-written mirror of supabase/migrations/20261226092246_core_schema.sql.
// Keep these in sync with the migration by hand until Milestone-level CI
// generates them from the live schema (`supabase gen types typescript`).

export type OrderStatus =
  | "pending_proposal"
  | "proposal_ready"
  | "pending_buy"
  | "bought"
  | "open"
  | "won"
  | "lost"
  | "sold"
  | "error"
  | "cancelled";

export type BrokerAccountStatus = "active" | "revoked" | "error";

export type AuditActor = "user" | "system" | "worker";

export interface Profile {
  id: string;
  display_name: string | null;
  avatar_url: string | null;
  created_at: string;
  updated_at: string;
}

/**
 * Client-visible broker account metadata. Never carries the token — see
 * `BrokerAccountSecret`, which has no RLS policy reachable from the browser
 * at all and is only ever touched by server-side code with the
 * service_role key.
 */
export interface BrokerAccount {
  id: string;
  user_id: string;
  deriv_loginid: string;
  deriv_user_id: number | null;
  is_virtual: boolean;
  currency: string;
  scopes: string[];
  status: BrokerAccountStatus;
  /** Hard safeguard: always false until real-money execution is authorized platform-wide. */
  live_trading_enabled: false;
  connected_at: string;
  last_authorized_at: string | null;
  revoked_at: string | null;
  created_at: string;
  updated_at: string;
}

/**
 * Server-only. `access_token_ciphertext` is AES-256-GCM ciphertext produced
 * by application code (see apps/worker's token crypto helper), never
 * plaintext, and never decrypted inside Postgres.
 */
export interface BrokerAccountSecret {
  broker_account_id: string;
  access_token_ciphertext: string;
  token_version: number;
  created_at: string;
  updated_at: string;
}

export interface RiskProfile {
  id: string;
  user_id: string;
  max_risk_per_trade_pct: number;
  max_daily_loss_pct: number;
  max_open_positions: number;
  kill_switch_engaged: boolean;
  kill_switch_engaged_at: string | null;
  kill_switch_reason: string | null;
  created_at: string;
  updated_at: string;
}

export interface Order {
  id: string;
  user_id: string;
  broker_account_id: string;
  idempotency_key: string;
  is_virtual: boolean;
  symbol: string;
  contract_type: string;
  currency: string;
  stake: number;
  duration: number | null;
  duration_unit: string | null;
  proposal_id: string | null;
  proposal_payload: Record<string, unknown> | null;
  deriv_contract_id: number | null;
  status: OrderStatus;
  buy_price: number | null;
  payout: number | null;
  profit: number | null;
  error_message: string | null;
  opened_at: string | null;
  settled_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface AuditLog {
  id: string;
  user_id: string | null;
  actor: AuditActor;
  action: string;
  resource_type: string | null;
  resource_id: string | null;
  metadata: Record<string, unknown>;
  created_at: string;
}
