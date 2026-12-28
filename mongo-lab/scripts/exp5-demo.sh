#!/usr/bin/env bash
# Experiment 5: unindexed, unbounded queries -> denial of service.
#   bash scripts/exp5-demo.sh       whole experiment (stage A, fix, stage B)
#   bash scripts/exp5-demo.sh a     only stage A (reset + show the vulnerability)
#   bash scripts/exp5-demo.sh b     only the fix + stage B
# Every command is printed before it runs, so the session log reads like a lab notebook.
set -uo pipefail
cd "$(dirname "$0")/.."
MODE=${1:-all}
export B=http://127.0.0.1:5000 COMPOSE_PROGRESS=quiet
step() { echo; echo "==================== $* ===================="; }
run()  { echo "\$ $*"; bash -c "$*"; echo; }

# Needs Experiment 3 done: authentication on and lab_admin's password in .env.
[ -f .env ] && grep -q '^LAB_ADMIN_PASS=' .env || { echo "Run Experiment 3 first (.env with LAB_ADMIN_PASS missing)."; exit 1; }
set -a; . ./.env; set +a

# q "<js>" : mongosh as lab_admin; the password goes in an environment variable, never on the command line.
q() { docker exec -e LAB_ADMIN_PASS mongo-lab mongosh --quiet --eval \
        "db.getSiblingDB('admin').auth('lab_admin', process.env.LAB_ADMIN_PASS); $1"; }

# explain_q : how MongoDB runs the app's query "orders of one customer, newest first, 20 rows".
export EXPLAIN_JS=$(cat <<'JS'
const e = db.getSiblingDB('security_lab').orders.find({customer: 'cust00042'})
            .sort({created_at: -1}).limit(20).explain('executionStats');
const st = [];
(function walk(o) { if (o && typeof o === 'object') { if (o.stage) st.push(o.stage); Object.values(o).forEach(walk); } })(e.queryPlanner.winningPlan);
printjson({ plan: [...new Set(st)].join(' > '), returned: e.executionStats.nReturned,
            index_keys_read: e.executionStats.totalKeysExamined, documents_read: e.executionStats.totalDocsExamined,
            time_ms: e.executionStats.executionTimeMillis });
JS
)
explain_q() { q "$EXPLAIN_JS"; }

# load <route> : 30 requests, 10 at the same time, each for a different customer.
#                A normal page (/profile/safe) is timed before and during the load to show the effect on other users.
load() {
  local f; f=$(mktemp)
  echo "normal page alone:       $(curl -s -o /dev/null -w '%{time_total}' "$B/profile/safe?username=amelia3")s"
  local t0; t0=$(date +%s.%N)
  ( seq 10 39 | xargs -P 10 -I{} curl -s -o /dev/null -w '%{time_total}\n' "$B$1cust000{}" > "$f" ) &
  sleep 0.3
  echo "normal page during load: $(curl -s -o /dev/null -w '%{time_total}' "$B/profile/safe?username=amelia3")s"
  wait
  awk -v t0="$t0" -v t1="$(date +%s.%N)" '{s+=$1; if($1>m)m=$1} END{printf "30 requests: average %.3fs, slowest %.3fs, all done after %.2fs\n", s/NR, m, t1-t0}' "$f"
  rm -f "$f"
}

# timeout_demo : the same heavy full-collection sort, but with a 50 ms time limit like the safe route uses.
timeout_demo() { q "try { db.getSiblingDB('security_lab').orders.find({}).sort({ship_to: 1}).maxTimeMS(50).toArray(); print('finished'); }
                    catch (e) { print('MongoDB stopped the query: ' + e.codeName); }"; }
export -f q explain_q load timeout_demo

if [ "$MODE" != b ]; then
step "1. Rebuild the app (adds /orders/unsafe and /orders/safe)"
run "docker compose up -d --build app"
sleep 4

step "2. Load 300,000 orders with no index on customer / created_at (stage A starting point)"
run "docker cp scripts/seed-exp5.js mongo-lab:/tmp/ && docker exec -e LAB_ADMIN_PASS mongo-lab mongosh --quiet /tmp/seed-exp5.js"

step "STAGE A1 - how MongoDB runs the query without an index"
run "explain_q"

step "STAGE A2 - one request each"
run "curl -s '$B/orders/unsafe?customer=cust00042&limit=20' | jq -c '{count, took_ms}'"
run "curl -s '$B/orders/safe?customer=cust00042&limit=20' | jq -c '{count, took_ms}'"
run "curl -s '$B/orders/unsafe?limit=50000' | jq -c '{count, took_ms}'"

step "STAGE A3 - 30 requests at once (10 in parallel)"
run "load '/orders/unsafe?limit=20&customer='"
[ "$MODE" = a ] && { step "Stage A finished (run with 'b' to apply the fix)"; exit 0; }
fi

step "3. Apply the fix: compound index that matches the query (filter customer, sort created_at)"
run "q \"db.getSiblingDB('security_lab').orders.createIndex({customer: 1, created_at: -1})\""
run "q \"db.getSiblingDB('security_lab').orders.getIndexes().map(i => i.name)\""

step "STAGE B1 - how MongoDB runs the same query with the index"
run "explain_q"

step "STAGE B2 - one request each"
run "curl -s '$B/orders/unsafe?customer=cust00042&limit=20' | jq -c '{count, took_ms}'"
run "curl -s '$B/orders/safe?customer=cust00042&limit=20' | jq -c '{count, took_ms}'"

step "STAGE B3 - the same 30 requests at once, against the safe route"
run "load '/orders/safe?limit=20&customer='"

step "STAGE B4 - the index does not help every query: bounds and a time limit are still needed"
run "curl -s '$B/orders/unsafe?limit=50000' | jq -c '{count, took_ms}'"
run "curl -s '$B/orders/safe?limit=50000' | jq -c ."
run "curl -s '$B/orders/safe?customer=cust00042&limit=50000' | jq -c ."
run "timeout_demo"

step "Experiment 5 finished"
