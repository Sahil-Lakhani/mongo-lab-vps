#!/usr/bin/env bash
# Runs the whole of Experiment 4 (insecure cryptographic storage & field exposure) in order.
# Stage A shows the insecure storage, then the fix runs, then stage B shows the same checks again.
# Every command is printed before it runs, so the session log reads like a lab notebook.
set -uo pipefail
cd "$(dirname "$0")/.."
B=http://127.0.0.1:5000
export COMPOSE_PROGRESS=quiet
step() { echo; echo "==================== $* ===================="; }
run()  { echo "\$ $*"; bash -c "$*"; echo; }

# Needs Experiment 3 done: authentication on and lab_admin's password in .env.
[ -f .env ] && grep -q '^LAB_ADMIN_PASS=' .env || { echo "Run Experiment 3 first (.env with LAB_ADMIN_PASS missing)."; exit 1; }
# Encryption key for the fix: 32 random bytes, URL-safe base64 (Fernet key format). Kept in .env, never in MongoDB.
grep -q '^EXP4_FERNET_KEY=' .env || { umask 077; echo "EXP4_FERNET_KEY=$(openssl rand -base64 32 | tr '+/' '-_')" >> .env; }
set -a; . ./.env; set +a

# q "<js>"  : run a mongosh query as lab_admin. The password travels as an environment variable,
#             never as a command-line argument (other users on this shared VPS could see those with ps).
q() { docker exec -e LAB_ADMIN_PASS mongo-lab mongosh --quiet --eval \
        "db.getSiblingDB('admin').auth('lab_admin', process.env.LAB_ADMIN_PASS); $1"; }
# backup_check : take a full mongodump backup and count secrets readable in it as plain text.
backup_check() {
  umask 077; local f; f=$(mktemp)          # private temp file (mode 600)
  docker exec -e LAB_ADMIN_PASS mongo-lab sh -c \
    'printf "password: %s\n" "$LAB_ADMIN_PASS" > /tmp/d.yml && mongodump --config /tmp/d.yml -u lab_admin --authenticationDatabase admin --archive 2>/dev/null; rm -f /tmp/d.yml' > "$f"
  echo "backup size: $(du -h "$f" | cut -f1)"
  echo "plaintext passwords found:     $(grep -a -o 'test-pass-[0-9]*' "$f" | sort -u | wc -l)"
  echo "plaintext API tokens found:    $(grep -a -o 'svc_[0-9a-f]\{40\}' "$f" | sort -u | wc -l)"
  echo "plaintext bank accounts found: $(grep -a -o 'TEST-ACCT-[0-9]*' "$f" | sort -u | wc -l)"
  rm -f "$f"
}
export -f q backup_check

step "1. Rebuild the app (adds argon2 + cryptography libraries and the /profile routes)"
run "docker compose up -d --build app"
sleep 4

step "2. Load the insecure data (stage A starting point)"
run "docker cp scripts/seed-exp4.js mongo-lab:/tmp/ && docker exec -e LAB_ADMIN_PASS mongo-lab mongosh --quiet /tmp/seed-exp4.js"

step "STAGE A1 - what is stored in MongoDB"
run "q \"db.getSiblingDB('security_lab').users.findOne({_id:3},{_id:0,username:1,password:1,reset_token:1})\""
run "q \"db.getSiblingDB('security_lab').api_tokens.find({},{_id:0,service:1,token:1}).toArray()\""
run "q \"db.getSiblingDB('security_lab').legacy_accounts.find({},{_id:0,username:1,password_hash:1}).toArray()\""
run "q \"db.getSiblingDB('hr_payroll').employees.findOne({_id:1},{_id:0,name:1,bank_account:1})\""

step "STAGE A2 - field exposure through the API"
run "curl -s '$B/profile/unsafe?username=amelia3' | jq -c ."
run "curl -s '$B/profile/safe?username=amelia3' | jq -c ."

step "STAGE A3 - secrets readable in a normal database backup"
run "backup_check"

step "STAGE A4 - why MD5 / SHA-256 are weak for passwords: guesses per second"
run "docker exec lab-app python exp4_tools.py speed"

step "3. Apply the fix: hash passwords and tokens, encrypt personal data"
run "docker compose run --rm -e LAB_ADMIN_PASS -e EXP4_FERNET_KEY app python exp4_migrate.py"

step "STAGE B1 - what is stored in MongoDB now"
run "q \"db.getSiblingDB('security_lab').users.findOne({_id:3},{_id:0,username:1,password:1,reset_token:1,reset_token_sha256:1})\""
run "q \"db.getSiblingDB('security_lab').api_tokens.find({},{_id:0,service:1,token:1,token_hint:1,token_sha256:1}).toArray()\""
run "q \"db.getSiblingDB('security_lab').legacy_accounts.find({},{_id:0,username:1,scheme:1,password_hash:1}).toArray()\""
run "q \"db.getSiblingDB('hr_payroll').employees.findOne({_id:1},{_id:0,name:1,bank_account:1,bank_account_enc:1})\""

step "STAGE B2 - field exposure: unsafe route still leaks (now only hashes), safe route shows public fields"
run "curl -s '$B/profile/unsafe?username=amelia3' | jq -c ."
run "curl -s '$B/profile/safe?username=amelia3' | jq -c ."

step "STAGE B3 - the same backup check"
run "backup_check"

step "STAGE B4 - login still works with argon2id hashes"
run "curl -s -X POST $B/login/safe -H 'Content-Type: application/json' -d '{\"username\":\"amelia3\",\"password\":\"test-pass-3\"}' | jq -c ."
run "curl -s -X POST $B/login/safe -H 'Content-Type: application/json' -d '{\"username\":\"amelia3\",\"password\":\"wrong\"}' | jq -c ."

step "STAGE B5 - encrypted personal data needs the key"
run "docker compose run --rm -e LAB_ADMIN_PASS -e EXP4_FERNET_KEY app python exp4_tools.py decrypt"

step "Experiment 4 finished"
