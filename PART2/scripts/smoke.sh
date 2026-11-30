#!/usr/bin/env bash
set -Eeuo pipefail

BASE_URL="${BASE_URL:-http://127.0.0.1:${COURSE_HTTP_PORT:-8080}}"

assert_json_field() {
  local endpoint="$1"
  local field="$2"
  local expected="$3"
  local body
  body="$(curl --fail --silent --show-error --max-time 5 "${BASE_URL}${endpoint}")"
  python3 - "${body}" "${field}" "${expected}" <<'PY'
import json
import sys

payload = json.loads(sys.argv[1])
field, expected = sys.argv[2], sys.argv[3]
actual = payload.get(field)
if str(actual) != expected:
    raise SystemExit(f"{field}: expected {expected!r}, observed {actual!r}")
PY
}

assert_json_field "/healthz" "status" "ok"
assert_json_field "/readyz" "status" "ready"
assert_json_field "/version" "application" "parisrun-api"

curl --fail --silent --show-error --max-time 5 "${BASE_URL}/" | grep -qi "ParisRun"
curl --fail --silent --show-error --max-time 5 "${BASE_URL}/api/monuments" | grep -q "monuments"
curl --fail --silent --show-error --max-time 5 "${BASE_URL}/api/routes" | grep -q "routes"

echo "PASS: ParisRun frontend, liveness, readiness, monuments, and routes checks succeeded"
