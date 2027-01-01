#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f .env ]; then
  umask 077
  {
    echo "MONGO_ROOT_USER=ctf_root"
    echo "MONGO_ROOT_PASS=$(openssl rand -hex 16)"
    for v in C1 C2 C3 C4 C5 META; do echo "${v}_PASS=$(openssl rand -hex 16)"; done
  } > .env
  echo "Created .env with fresh random passwords."
fi
set -a; . ./.env; set +a

if [ "${1:-}" != "--reseed" ]; then
  mkdir -p data
  docker compose up -d --build
fi

ready=no
for i in $(seq 1 45); do
  if docker exec ctf-mongo mongosh -u "$MONGO_ROOT_USER" -p "$MONGO_ROOT_PASS" --authenticationDatabase admin \
       --quiet --eval 'db.adminCommand({ping:1}).ok' >/dev/null 2>&1; then ready=yes; break; fi
  sleep 2
done
if [ "$ready" != yes ]; then
  echo "MongoDB root login still failing. Last log lines:"; docker logs --tail 30 ctf-mongo; exit 1
fi

docker exec \
  -e C1_PASS -e C2_PASS -e C3_PASS -e C4_PASS -e C5_PASS -e META_PASS \
  ctf-mongo mongosh -u "$MONGO_ROOT_USER" -p "$MONGO_ROOT_PASS" --authenticationDatabase admin \
  --quiet /scripts/seed.js

docker compose restart app
docker compose ps
echo
echo "CTF running on http://127.0.0.1:5001 (VPS only)."
echo "Play from your laptop with:  ssh -L 5001:127.0.0.1:5001 sahil@<vps>   then open http://127.0.0.1:5001"
