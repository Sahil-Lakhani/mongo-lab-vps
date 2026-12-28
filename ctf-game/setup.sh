#!/usr/bin/env bash
# Builds and (re)seeds the CTF. Re-running is a full reset: fresh flags, fresh data.
#   bash setup.sh          build, start, seed
#   bash setup.sh --reseed re-seed only (containers already up) - also makes fresh flags
set -euo pipefail
cd "$(dirname "$0")"

# 1. On first run, create .env with random passwords (root + one per challenge + meta).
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

# 2. Build + start (unless we are only re-seeding).
if [ "${1:-}" != "--reseed" ]; then
  mkdir -p data
  docker compose up -d --build
fi

# 3. Wait until the ROOT login actually works (on first start mongod briefly runs without auth while
#    it creates the root user, so "container up" is not enough).
ready=no
for i in $(seq 1 45); do
  if docker exec ctf-mongo mongosh -u "$MONGO_ROOT_USER" -p "$MONGO_ROOT_PASS" --authenticationDatabase admin \
       --quiet --eval 'db.adminCommand({ping:1}).ok' >/dev/null 2>&1; then ready=yes; break; fi
  sleep 2
done
if [ "$ready" != yes ]; then
  echo "MongoDB root login still failing. Last log lines:"; docker logs --tail 30 ctf-mongo; exit 1
fi

# 4. Seed as root. Every per-challenge password is passed in the environment, never on a command line
#    (other users on this shared VPS could read command lines with ps).
docker exec \
  -e C1_PASS -e C2_PASS -e C3_PASS -e C4_PASS -e C5_PASS -e META_PASS \
  ctf-mongo mongosh -u "$MONGO_ROOT_USER" -p "$MONGO_ROOT_PASS" --authenticationDatabase admin \
  --quiet /scripts/seed.js

# 5. Restart the app so it reconnects with the freshly created scoped logins.
docker compose restart app
docker compose ps
echo
echo "CTF running on http://127.0.0.1:5001 (VPS only)."
echo "Play from your laptop with:  ssh -L 5001:127.0.0.1:5001 sahil@<vps>   then open http://127.0.0.1:5001"
