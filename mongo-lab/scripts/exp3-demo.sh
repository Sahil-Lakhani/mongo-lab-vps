#!/usr/bin/env bash
# Runs the whole of Experiment 3 (stages A, B, C from EXP3-RUNBOOK.md) in order, without questions.
# Every command is printed before it runs, so the session log reads like a lab notebook.
set -uo pipefail
cd "$(dirname "$0")/.."
B=http://127.0.0.1:5000
export COMPOSE_PROGRESS=quiet   # no spinner lines in the session log
step() { echo; echo "==================== $* ===================="; }
run()  { echo "\$ $*"; bash -c "$*"; echo; }

if grep -q 'authorization: enabled' config/mongod.conf; then
  echo "Auth is already ON, so stage A (no auth) cannot be shown again. Stopping."; exit 1
fi

step "1. Rebuild the app with the Exp 3 routes"
run "docker compose up -d --build app"
sleep 4

step "2. Create the second database: hr_payroll (fake)"
run "docker cp scripts/seed-hr.js mongo-lab:/tmp/ && docker exec mongo-lab mongosh --quiet /tmp/seed-hr.js"

step "STAGE A - authentication OFF (baseline)"
run "curl -s $B/dbuser | jq -c ."
run "curl -s '$B/export/unsafe?collection=products' | jq -c '{source, count}'"
run "curl -s '$B/export/unsafe?db=hr_payroll&collection=employees' | jq '{source, count, first: .results[0]}'"
run "curl -s '$B/export/safe?db=hr_payroll&collection=employees' | jq -c ."

step "3. Turn authentication ON and create the users"
run "bash scripts/exp3-auth.sh"

step "STAGE B - authentication ON, app logs in as root"
run "curl -s $B/dbuser | jq -c ."
run "curl -s '$B/export/unsafe?db=hr_payroll&collection=employees' | jq '{source, count, first: .results[0]}'"
run "curl -s '$B/export/unsafe?db=admin&collection=system.users' | jq -c '{source, count, users: [.results[].user]}'"

step "4. Switch the app to the least-privilege user"
run "bash scripts/use-app-user.sh least"

step "STAGE C - least privilege (the fix)"
run "curl -s $B/dbuser | jq -c ."
run "curl -s '$B/export/unsafe?collection=products' | jq -c '{source, count}'"
run "curl -s '$B/export/unsafe?db=hr_payroll&collection=employees' | jq -c '{source, count, error}'"
run "curl -s '$B/export/unsafe?db=admin&collection=system.users' | jq -c '{source, count, error}'"
run "curl -s '$B/export/safe?collection=products' | jq -c '{source, count}'"

step "5. Experiments 1 and 2 still work with read-only access"
run "curl -sG $B/search/safe --data-urlencode 'q=model 11' | jq -c '{count, error}'"
run "curl -s -X POST $B/login/safe -H 'Content-Type: application/json' -d '{\"username\":\"amelia3\",\"password\":\"test-pass-3\"}' | jq -c ."

step "6. App log: export requests and MongoDB refusals"
run "docker compose logs app --no-log-prefix | grep -E 'export|refused' | tail -12"

step "Experiment 3 finished"
