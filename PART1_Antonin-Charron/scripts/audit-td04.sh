#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. Vérification du modèle Compose et du binding loopback ==="
docker compose -p docker-delivery port proxy 80 | grep "127.0.0.1:8080"
docker inspect --format '{{json .HostConfig.PortBindings}}' docker-delivery-delivery-api-1 | grep -q "{}" && echo "API: non publiée (OK)"
docker inspect --format '{{json .HostConfig.PortBindings}}' docker-delivery-postgres-1 | grep -q "{}" && echo "Postgres: non publié (OK)"

echo "=== 2. Vérification du digest API et de la survie de la donnée TD03 ==="
docker inspect --format '{{.Image}}' docker-delivery-delivery-api-1
curl -sS http://127.0.0.1:8080/api/items/34 | grep "api-synthetic-item"

echo "=== 3. Vérification des preuves d'incident pré-réparation ==="
test -s evidence/TD04/incident-status.txt && echo "incident-status.txt: Présent"
test -s evidence/TD04/incident-proxy-logs.txt && echo "incident-proxy-logs.txt: Présent"
test -s evidence/TD04/incident-internal-api-check.txt && echo "incident-internal-api-check.txt: Présent"
test -s evidence/TD04/incident-postgres-check.txt && echo "incident-postgres-check.txt: Présent"

echo "=== 4. Vérification post-réparation (Smoke + Régression) ==="
curl -fail -sS http://127.0.0.1:8080/healthz >/dev/null && echo "/healthz: OK"
curl -fail -sS http://127.0.0.1:8080/readyz >/dev/null && echo "/readyz: OK"
bash scripts/regression.sh

echo "=== 5. Vérification de la complétude de OBSERVATIONS.md ==="
grep -q "502" evidence/TD04/OBSERVATIONS.md && echo "Symptôme 502 documenté"
grep -q "proxy_pass" evidence/TD04/OBSERVATIONS.md && echo "Cause et réparation documentées"
grep -q "limites" evidence/TD04/OBSERVATIONS.md && echo "Limites documentées"

echo "--- TOUS LES CRITÈRES SONT VALIDÉS ---"
