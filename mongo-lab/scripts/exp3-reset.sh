#!/usr/bin/env bash
# Puts the lab back to the Experiment 3 starting point (authentication OFF) so the experiment can be re-run.
# Deleting .env means exp3-auth.sh makes NEW random passwords next time (old ones become useless).
set -euo pipefail
cd "$(dirname "$0")/.."
sed -i '/authorization: enabled/d' config/mongod.conf   # auth OFF again
rm -f .env                                              # forget old passwords
unset MONGO_URI
docker compose restart mongo
docker compose up -d app                                # app back on the no-login URI
sleep 3
echo "Reset done. App login now:"; curl -s http://127.0.0.1:5000/dbuser
