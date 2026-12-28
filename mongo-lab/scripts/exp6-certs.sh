#!/usr/bin/env bash
# Experiment 6 fix, part 1: a private test CA and a server certificate for MongoDB.
#   tls/ca.key, tls/server.pem  - PRIVATE keys: owned by MongoDB's user (uid 999) inside the container, mode 600
#   tls-ca/ca.pem               - the CA certificate (public); clients use it to check the server is genuine
# Valid 30 days, lab use only. Safe to re-run: old files are replaced.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tls tls-ca
# Earlier runs left tls/ owned by uid 999: hand it back to us first (done as root inside a throwaway container).
docker run --rm -v "$PWD/tls:/t" mongo:8.0 sh -c "rm -rf /t/* && chown $(id -u):$(id -g) /t && chmod 700 /t"

umask 077
openssl req -x509 -newkey rsa:3072 -nodes -days 30 -subj "/CN=mongo-lab test CA" \
        -keyout tls/ca.key -out tls-ca/ca.pem 2>/dev/null
openssl req -newkey rsa:3072 -nodes -subj "/CN=mongo" -keyout tls/server.key -out tls/server.csr 2>/dev/null
# The names clients use to reach MongoDB: "mongo" (the app, on the Docker network) and localhost (mongosh, admin).
printf 'subjectAltName=DNS:mongo,DNS:mongo-lab,DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth\n' > tls/ext.cnf
openssl x509 -req -in tls/server.csr -CA tls-ca/ca.pem -CAkey tls/ca.key -CAcreateserial -days 30 \
        -extfile tls/ext.cnf -out tls/server.crt 2>/dev/null
cat tls/server.key tls/server.crt > tls/server.pem          # mongod wants key + certificate in one file
rm -f tls/server.csr tls/ext.cnf tls/server.key tls/server.crt tls-ca/ca.srl tls/ca.srl
chmod 755 tls-ca && chmod 644 tls-ca/ca.pem

# mongod runs as uid 999 in the container: give it the private files, nobody else can read them.
docker run --rm -v "$PWD/tls:/t" mongo:8.0 sh -c "chown -R 999:999 /t && chmod 700 /t && chmod 600 /t/*"
openssl x509 -in tls-ca/ca.pem -noout -subject -enddate
