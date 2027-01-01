#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a

case "${1:-}" in
  overpriv) U=app_overpriv; P=$OVERPRIV_PASS ;;
  least)    U=app_least;    P=$LEAST_PASS ;;
  *) echo "usage: bash scripts/use-app-user.sh overpriv|least"; exit 1 ;;
esac

URI="mongodb://$U:$P@mongo:27017/security_lab?authSource=admin"
sed -i '/^MONGO_URI=/d' .env
echo "MONGO_URI=$URI" >> .env
export MONGO_URI="$URI"
docker compose up -d app
sleep 3
echo "App now connects to MongoDB as: $U"
