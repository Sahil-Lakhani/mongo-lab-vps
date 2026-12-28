#!/usr/bin/env bash
# Experiment 6: switch TLS OFF again (stage A state), so the experiment can be repeated
# and the Exp 1-5 demo scripts (which connect without TLS) work again.
set -uo pipefail
cd "$(dirname "$0")/.."
export COMPOSE_PROGRESS=quiet
sed -i '/^  tls:/,/certificateKeyFile/d' config/mongod.conf                      # remove the tls: block
sed -i '/^MONGO_URI=/ s|&tls=true&tlsCAFile=/app/tls/ca.pem||' .env           # app connects without TLS
set -a; . ./.env; set +a
docker compose up -d mongo >/dev/null && docker compose restart mongo >/dev/null
for i in $(seq 30); do
  docker exec mongo-lab mongosh --quiet --eval 'db.runCommand({ping:1}).ok' >/dev/null 2>&1 && break; sleep 2
done
docker compose up -d app >/dev/null
echo "TLS is OFF: mongod.conf has no tls block, the app URI has no tls option."
