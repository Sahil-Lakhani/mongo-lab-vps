#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
  umask 077
  printf 'LAB_ADMIN_PASS=%s\nOVERPRIV_PASS=%s\nLEAST_PASS=%s\n' \
    "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" "$(openssl rand -hex 16)" > .env
  echo "Created .env with 3 random passwords"
fi
set -a; . ./.env; set +a

AUTH=()
if grep -q 'authorization: enabled' config/mongod.conf; then
  AUTH=(-u lab_admin -p "$LAB_ADMIN_PASS" --authenticationDatabase admin)
fi
docker cp scripts/create-users.js mongo-lab:/tmp/create-users.js
docker exec -e LAB_ADMIN_PASS -e OVERPRIV_PASS -e LEAST_PASS mongo-lab \
  mongosh "${AUTH[@]}" --quiet /tmp/create-users.js
docker exec mongo-lab rm -f /tmp/create-users.js

if ! grep -q 'authorization: enabled' config/mongod.conf; then
  sed -i 's/^security:$/security:\n  authorization: enabled   # Exp 3 fix: every connection must log in/' config/mongod.conf
  echo "Enabled authorization in config/mongod.conf"
fi
docker compose restart mongo

for i in $(seq 1 30); do
  docker exec mongo-lab mongosh -u lab_admin -p "$LAB_ADMIN_PASS" --authenticationDatabase admin \
    --quiet --eval 'db.adminCommand({ping:1}).ok' >/dev/null 2>&1 && break
  sleep 2
done
echo "Anonymous access now (should be refused):"
docker exec mongo-lab mongosh --quiet --eval 'db.getSiblingDB("security_lab").products.countDocuments()' 2>&1 | tail -1 || true

bash scripts/use-app-user.sh overpriv
