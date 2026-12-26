#!/usr/bin/env bash
# Applies every migration in supabase/migrations/ to a throwaway local
# Postgres database, then exercises the RLS policies as anon,
# authenticated (as two different simulated users) and service_role to
# confirm row isolation actually holds. Requires a local `psql` with a
# reachable Postgres server (e.g. `service postgresql start`); never
# touches the real Supabase project.
#
# Usage: supabase/tests/run_rls_tests.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
MIGRATIONS_DIR="$REPO_ROOT/supabase/migrations"
DB_NAME="jxtrading_rls_test"
PSQL_SUPERUSER=(sudo -u postgres psql -v ON_ERROR_STOP=1)

pass_count=0
fail_count=0

check() {
  local description="$1"
  local expected="$2"
  local actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "PASS: $description"
    pass_count=$((pass_count + 1))
  else
    echo "FAIL: $description (expected '$expected', got '$actual')"
    fail_count=$((fail_count + 1))
  fi
}

run_as() {
  # run_as <role> <jwt-sub-uuid-or-empty> <sql>
  local role="$1"
  local sub="$2"
  local sql="$3"
  sudo -u postgres psql -d "$DB_NAME" -tAq -v ON_ERROR_STOP=1 <<SQL
set role '$role';
do \$\$ begin
  -- false = session-scoped (not transaction-local): each top-level
  -- statement in a psql script is its own implicit transaction, so a
  -- transaction-local (true) setting would vanish before the next line.
  perform set_config('request.jwt.claim.sub', '$sub', false);
  perform set_config('request.jwt.claim.role', '$role', false);
end \$\$;
$sql
SQL
}

echo "== Resetting test database: $DB_NAME =="
"${PSQL_SUPERUSER[@]}" -c "drop database if exists $DB_NAME;"
"${PSQL_SUPERUSER[@]}" -c "create database $DB_NAME;"

echo "== Applying auth/role stub =="
sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -f "$SCRIPT_DIR/00_auth_stub.sql" > /dev/null

echo "== Applying migrations =="
for f in "$MIGRATIONS_DIR"/*.sql; do
  echo "  -> $(basename "$f")"
  sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -f "$f" > /dev/null
done

echo "== Seeding two fake auth users =="
USER_A=$(sudo -u postgres psql -d "$DB_NAME" -tAq -c \
  "insert into auth.users (email) values ('a@example.test') returning id;")
USER_B=$(sudo -u postgres psql -d "$DB_NAME" -tAq -c \
  "insert into auth.users (email) values ('b@example.test') returning id;")
echo "  user A = $USER_A"
echo "  user B = $USER_B"

echo "== profiles: auto-provisioned by the on_auth_user_created trigger =="
COUNT=$(sudo -u postgres psql -d "$DB_NAME" -tAq -c "select count(*) from public.profiles;")
check "profiles row auto-created for both users" "2" "$COUNT"

echo "== profiles RLS =="
OUT=$(run_as authenticated "$USER_A" "select count(*) from public.profiles;")
check "user A sees only their own profile" "1" "$OUT"

OUT=$(run_as anon "" "select count(*) from public.profiles;" || true)
check "anon sees zero profiles" "0" "$OUT"

echo "== broker_accounts / broker_account_secrets: seed as service_role =="
BROKER_ID=$(sudo -u postgres psql -d "$DB_NAME" -tAq -c "
  set role service_role;
  insert into public.broker_accounts (user_id, deriv_loginid, is_virtual, currency)
  values ('$USER_A', 'VRTC000001', true, 'USD')
  returning id;
")
sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -c "
  set role service_role;
  insert into public.broker_account_secrets (broker_account_id, access_token_ciphertext)
  values ('$BROKER_ID', 'ciphertext-not-a-real-token');
" > /dev/null

OUT=$(run_as authenticated "$USER_A" "select count(*) from public.broker_accounts;")
check "user A sees their own broker_accounts row" "1" "$OUT"

OUT=$(run_as authenticated "$USER_B" "select count(*) from public.broker_accounts;")
check "user B sees zero broker_accounts rows (not theirs)" "0" "$OUT"

OUT=$(run_as authenticated "$USER_A" "select count(*) from public.broker_account_secrets;" || true)
check "user A sees zero rows in broker_account_secrets (no policy at all)" "0" "$OUT"

set +e
run_as authenticated "$USER_A" "
  insert into public.broker_accounts (user_id, deriv_loginid, is_virtual, currency)
  values ('$USER_A', 'VRTC999999', true, 'USD');
" > /tmp/insert_attempt.log 2>&1
INSERT_RC=$?
set -e
if [[ $INSERT_RC -ne 0 ]]; then
  echo "PASS: authenticated client cannot insert into broker_accounts directly"
  pass_count=$((pass_count + 1))
else
  echo "FAIL: authenticated client was able to insert into broker_accounts directly"
  fail_count=$((fail_count + 1))
fi

echo "== orders: client is read-only, execution service writes via service_role =="
ORDER_ID=$(sudo -u postgres psql -d "$DB_NAME" -tAq -c "
  set role service_role;
  insert into public.orders
    (user_id, broker_account_id, idempotency_key, is_virtual, symbol, contract_type, currency, stake)
  values
    ('$USER_A', '$BROKER_ID', 'idem-key-1', true, 'R_100', 'CALL', 'USD', 10.00)
  returning id;
")

OUT=$(run_as authenticated "$USER_A" "select count(*) from public.orders;")
check "user A sees their own order" "1" "$OUT"

OUT=$(run_as authenticated "$USER_B" "select count(*) from public.orders;")
check "user B sees zero orders (not theirs)" "0" "$OUT"

set +e
run_as authenticated "$USER_A" "
  insert into public.orders
    (user_id, broker_account_id, idempotency_key, is_virtual, symbol, contract_type, currency, stake)
  values
    ('$USER_A', '$BROKER_ID', 'idem-key-client-attempt', true, 'R_100', 'CALL', 'USD', 10.00);
" > /tmp/order_insert_attempt.log 2>&1
ORDER_INSERT_RC=$?
set -e
if [[ $ORDER_INSERT_RC -ne 0 ]]; then
  echo "PASS: authenticated client cannot insert orders directly"
  pass_count=$((pass_count + 1))
else
  echo "FAIL: authenticated client was able to insert orders directly"
  fail_count=$((fail_count + 1))
fi

echo "== idempotency: duplicate idempotency_key for the same user is rejected =="
set +e
sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -c "
  set role service_role;
  insert into public.orders
    (user_id, broker_account_id, idempotency_key, is_virtual, symbol, contract_type, currency, stake)
  values
    ('$USER_A', '$BROKER_ID', 'idem-key-1', true, 'R_100', 'CALL', 'USD', 10.00);
" > /tmp/dup_idem.log 2>&1
DUP_RC=$?
set -e
if [[ $DUP_RC -ne 0 ]]; then
  echo "PASS: duplicate idempotency_key rejected by unique constraint"
  pass_count=$((pass_count + 1))
else
  echo "FAIL: duplicate idempotency_key was NOT rejected"
  fail_count=$((fail_count + 1))
fi

echo "== audit_logs: append-only, read-only to the owning user =="
sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -c "
  set role service_role;
  insert into public.audit_logs (user_id, actor, action, resource_type, resource_id)
  values ('$USER_A', 'system', 'order.created', 'order', '$ORDER_ID');
" > /dev/null

OUT=$(run_as authenticated "$USER_A" "select count(*) from public.audit_logs;")
check "user A sees their own audit log row" "1" "$OUT"

OUT=$(run_as authenticated "$USER_B" "select count(*) from public.audit_logs;")
check "user B sees zero audit log rows (not theirs)" "0" "$OUT"

# RLS denies DELETE by filtering rows (no matching policy => the implicit
# USING clause is false for every row), not by raising an error, so the
# command "succeeds" with a DELETE 0 tag. We check that tag, not the exit
# code: a thrown error would also be an acceptable outcome, but a silent
# DELETE 1 would not.
DELETE_TAG=$(sudo -u postgres psql -d "$DB_NAME" -tA -v ON_ERROR_STOP=1 <<SQL
set role 'authenticated';
do \$\$ begin
  perform set_config('request.jwt.claim.sub', '$USER_A', false);
  perform set_config('request.jwt.claim.role', 'authenticated', false);
end \$\$;
delete from public.audit_logs where user_id = '$USER_A';
SQL
)
check "authenticated client's DELETE on audit_logs affects 0 rows" "DELETE 0" "$(echo "$DELETE_TAG" | tail -1 | xargs)"

echo "== live_trading_enabled hard safeguard =="
set +e
sudo -u postgres psql -d "$DB_NAME" -v ON_ERROR_STOP=1 -c "
  set role service_role;
  update public.broker_accounts set live_trading_enabled = true where id = '$BROKER_ID';
" > /tmp/live_trading_attempt.log 2>&1
LIVE_RC=$?
set -e
if [[ $LIVE_RC -ne 0 ]]; then
  echo "PASS: live_trading_enabled cannot be set to true (CHECK constraint)"
  pass_count=$((pass_count + 1))
else
  echo "FAIL: live_trading_enabled was set to true -- safeguard failed"
  fail_count=$((fail_count + 1))
fi

echo "== service_role: full access regardless of RLS =="
OUT=$(sudo -u postgres psql -d "$DB_NAME" -tAq -c "
  set role service_role;
  select count(*) from public.broker_account_secrets;
")
check "service_role can read broker_account_secrets" "1" "$OUT"

echo
echo "================================================================"
echo "RESULTS: $pass_count passed, $fail_count failed"
echo "================================================================"

"${PSQL_SUPERUSER[@]}" -c "drop database if exists $DB_NAME;" > /dev/null

if [[ $fail_count -gt 0 ]]; then
  exit 1
fi
