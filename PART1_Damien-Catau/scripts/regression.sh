#!/usr/bin/env bash
set -Eeuo pipefail

BASE_URL="${BASE_URL:-http://127.0.0.1:${COURSE_HTTP_PORT:-8080}}"

curl --fail --silent --show-error --max-time 5 "${BASE_URL}/healthz" | grep -q '"status":"ok"'
curl --fail --silent --show-error --max-time 5 "${BASE_URL}/readyz" | grep -q '"status":"ready"'
curl --fail --silent --show-error --max-time 5 "${BASE_URL}/api/items" | grep -q '"items"'
curl --fail --silent --show-error --max-time 5 "${BASE_URL}/version" | grep -q '"application":"delivery-api"'

if [[ -n "${EXPECTED_GIT_SHA:-}" ]]; then
  curl --fail --silent --show-error --max-time 5 "${BASE_URL}/version" | grep -q "${EXPECTED_GIT_SHA}"
fi

test "$(docker inspect --format '{{json .HostConfig.PortBindings}}' docker-delivery-delivery-api-1)" = "{}"
test "$(docker inspect --format '{{json .HostConfig.PortBindings}}' docker-delivery-postgres-1)" = "{}"

echo "PASS: regression, isolation, and release-identity checks succeeded"
