#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
sed -i '/authorization: enabled/d' config/mongod.conf
rm -f .env
unset MONGO_URI
docker compose restart mongo
docker compose up -d app
sleep 3
echo "Reset done. App login now:"; curl -s http://127.0.0.1:5000/dbuser
