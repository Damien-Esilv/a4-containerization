#!/usr/bin/env bash
set -Eeuo pipefail

APP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
COMPOSE_PROJECT="${COMPOSE_PROJECT_NAME:-docker-delivery}"
BASE_URL="${BASE_URL:-http://127.0.0.1:${COURSE_HTTP_PORT:-8080}}"
BASELINE_ID="${TD03_BASELINE_ID:-34}"
BASELINE_NAME="${TD03_BASELINE_NAME:-api-synthetic-item}"

die() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

wait_for_proxy_ready() {
  local attempt
  for attempt in $(seq 1 15); do
    if curl --fail --silent --max-time 2 "${BASE_URL}/readyz" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

api_id="$(docker compose -p "$COMPOSE_PROJECT" ps -q delivery-api)"
[[ -n "$api_id" ]] || die "delivery-api container is not running"
running_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"

target_image="${DELIVERY_API_IMAGE:-$running_image}"
if [[ "$running_image" != "$target_image" ]]; then
  die "running delivery-api image ($running_image) does not match DELIVERY_API_IMAGE ($target_image)"
fi
[[ "$target_image" == ghcr.io/*@sha256:* ]] || \
  die "delivery-api image must be an immutable GHCR digest (observed: $target_image)"

# 1. Identity-aware smoke check (fails immediately on EXPECTED_GIT_SHA mismatch)
BASE_URL="$BASE_URL" bash "$APP_ROOT/scripts/smoke.sh"

# 2. Verify TD03 persisted baseline item before container recreation
baseline_body="$(curl --fail --silent --show-error --max-time 5 "${BASE_URL}/api/items/${BASELINE_ID}")"
python3 - "$baseline_body" "$BASELINE_ID" "$BASELINE_NAME" <<'PY'
import json, sys
item = json.loads(sys.argv[1])
exp_id = int(sys.argv[2])
exp_name = sys.argv[3]
if item.get("id") != exp_id or item.get("name") != exp_name:
    raise SystemExit(f"baseline item mismatch: expected id={exp_id} name={exp_name!r}, observed {item!r}")
PY

# 3. Create a real item via API
marker_name="regression-$(date -u +%Y%m%dT%H%M%SZ)-$$"
create_body="$(curl --fail --silent --show-error --max-time 5 \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"${marker_name}\"}" \
  "${BASE_URL}/api/items")"
created_id="$(python3 - "$create_body" "$marker_name" <<'PY'
import json, sys
item = json.loads(sys.argv[1])
exp_name = sys.argv[2]
if item.get("name") != exp_name or not isinstance(item.get("id"), int):
    raise SystemExit(f"unexpected create response: {item!r}")
print(item["id"])
PY
)"

# 4. Recreate ONLY delivery-api with the exact target digest (preserve postgres and volumes)
DELIVERY_API_IMAGE="$target_image" docker compose -p "$COMPOSE_PROJECT" up -d \
  --no-build --no-deps --force-recreate --wait --wait-timeout 120 delivery-api

new_api_id="$(docker compose -p "$COMPOSE_PROJECT" ps -q delivery-api)"
[[ -n "$new_api_id" ]] || die "delivery-api container missing after recreation"
post_image="$(docker inspect --format '{{.Config.Image}}' "$new_api_id")"
[[ "$post_image" == "$target_image" ]] || \
  die "delivery-api image changed after recreation: expected $target_image, observed $post_image"

wait_for_proxy_ready || die "proxy /readyz did not become ready after API recreation"

# 5. Re-verify smoke + identity and persistence of both created and baseline items
BASE_URL="$BASE_URL" bash "$APP_ROOT/scripts/smoke.sh"

post_created="$(curl --fail --silent --show-error --max-time 5 "${BASE_URL}/api/items/${created_id}")"
python3 - "$post_created" "$created_id" "$marker_name" <<'PY'
import json, sys
item = json.loads(sys.argv[1])
exp_id = int(sys.argv[2])
exp_name = sys.argv[3]
if item.get("id") != exp_id or item.get("name") != exp_name:
    raise SystemExit(f"created item lost or altered after API recreation: {item!r}")
PY

post_baseline="$(curl --fail --silent --show-error --max-time 5 "${BASE_URL}/api/items/${BASELINE_ID}")"
python3 - "$post_baseline" "$BASELINE_ID" "$BASELINE_NAME" <<'PY'
import json, sys
item = json.loads(sys.argv[1])
exp_id = int(sys.argv[2])
exp_name = sys.argv[3]
if item.get("id") != exp_id or item.get("name") != exp_name:
    raise SystemExit(f"baseline item mismatch after API recreation: {item!r}")
PY

printf 'PASS: regression verified release identity, baseline item %s, and persistence of item %s (%s) across API recreation (%s)\n' \
  "$BASELINE_ID" "$created_id" "$marker_name" "$target_image"
