#!/usr/bin/env bash
# Experiment 3: choose which database user the app logs in as, then recreate the app container.
#   bash scripts/use-app-user.sh overpriv   -> app_overpriv (role root)      = the mistake
#   bash scripts/use-app-user.sh least      -> app_least    (role shopApp)   = the fix
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a

case "${1:-}" in
  overpriv) U=app_overpriv; P=$OVERPRIV_PASS ;;
  least)    U=app_least;    P=$LEAST_PASS ;;
  *) echo "usage: bash scripts/use-app-user.sh overpriv|least"; exit 1 ;;
esac

# docker-compose.yml reads MONGO_URI from .env; replace the old line with the new one.
URI="mongodb://$U:$P@mongo:27017/security_lab?authSource=admin"
sed -i '/^MONGO_URI=/d' .env
echo "MONGO_URI=$URI" >> .env
# Also export it: Compose prefers a shell variable over .env, and the ". ./.env" above
# loaded the OLD value into this shell (that bug kept the app on app_overpriv in run 1).
export MONGO_URI="$URI"
docker compose up -d app
sleep 3
echo "App now connects to MongoDB as: $U"
