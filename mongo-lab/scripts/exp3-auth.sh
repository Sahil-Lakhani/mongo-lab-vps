#!/usr/bin/env bash
# Experiment 3, fix part 1: create database users, turn authentication ON,
# and point the app at the OVER-PRIVILEGED user first (so we can show auth alone is not enough).
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. Random passwords in .env (only readable by you; .env is in .gitignore).
if [ ! -f .env ]; then
  umask 077
  printf 'LAB_ADMIN_PASS=%s\nOVERPRIV_PASS=%s\nLEAST_PASS=%s\n' \
    "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" > .env
  echo "Created .env with 3 random passwords"
fi
set -a; . ./.env; set +a

# 2. Create users. If auth is already on (re-run), log in as lab_admin to do it.
AUTH=()
if grep -q 'authorization: enabled' config/mongod.conf; then
  AUTH=(-u lab_admin -p "$LAB_ADMIN_PASS" --authenticationDatabase admin)
fi
docker cp scripts/create-users.js mongo-lab:/tmp/create-users.js
docker exec -e LAB_ADMIN_PASS -e OVERPRIV_PASS -e LEAST_PASS mongo-lab \
  mongosh "${AUTH[@]}" --quiet /tmp/create-users.js
docker exec mongo-lab rm -f /tmp/create-users.js

# 3. Turn authentication on in mongod.conf (only once) and restart MongoDB.
if ! grep -q 'authorization: enabled' config/mongod.conf; then
  sed -i 's/^security:$/security:\n  authorization: enabled   # Exp 3 fix: every connection must log in/' config/mongod.conf
  echo "Enabled authorization in config/mongod.conf"
fi
docker compose restart mongo

# 4. Wait until lab_admin can log in, then show who exists.
for i in $(seq 1 30); do
  docker exec mongo-lab mongosh -u lab_admin -p "$LAB_ADMIN_PASS" --authenticationDatabase admin \
    --quiet --eval 'db.adminCommand({ping:1}).ok' >/dev/null 2>&1 && break
  sleep 2
done
echo "Anonymous access now (should be refused):"
docker exec mongo-lab mongosh --quiet --eval 'db.getSiblingDB("security_lab").products.countDocuments()' 2>&1 | tail -1 || true

# 5. App logs in as the over-privileged user for stage B of the experiment.
bash scripts/use-app-user.sh overpriv
