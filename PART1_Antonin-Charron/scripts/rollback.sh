#!/usr/bin/env bash
set -Eeuo pipefail

APP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ -f "$APP_ROOT/scripts/course-env.sh" ]]; then
  # shellcheck source=scripts/course-env.sh
  . "$APP_ROOT/scripts/course-env.sh"
fi

COMPOSE_PROJECT="${COMPOSE_PROJECT_NAME:-docker-delivery}"
STATE_DIR="${DEPLOY_STATE_DIR:-$APP_ROOT/deploy/state}"
CURRENT_FILE="$STATE_DIR/current-image"
PREVIOUS_FILE="$STATE_DIR/previous-image"
PENDING_FILE="$STATE_DIR/pending-operation"
BASE_URL="${BASE_URL:-http://127.0.0.1:${COURSE_HTTP_PORT:-8080}}"

if (($# > 0)); then
  printf 'Usage: bash scripts/rollback.sh\n' >&2
  exit 2
fi

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

validate_digest_ref() {
  local ref="$1"
  [[ "$ref" =~ ^ghcr\.io/[a-z0-9._-]+(/[a-z0-9._-]+)+@sha256:[a-f0-9]{64}$ ]] || \
    die "immutable lowercase GHCR digest required, got: $ref"
}

atomic_write() {
  local target="$1"
  local value="$2"
  local tmp
  mkdir -p -- "$(dirname -- "$target")"
  tmp="$(mktemp "${target}.tmp.XXXXXX")"
  printf '%s\n' "$value" > "$tmp"
  mv -f -- "$tmp" "$target"
}

read_state_file() {
  local path="$1"
  [[ -f "$path" ]] || return 1
  tr -d '\r\n' < "$path"
}

get_oci_revision() {
  local image_ref="$1"
  local rev
  rev="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$image_ref" 2>/dev/null || true)"
  [[ "$rev" =~ ^[a-f0-9]{40}$ ]] || \
    die "image $image_ref lacks a valid 40-character lowercase org.opencontainers.image.revision label (observed: ${rev:-<none>})"
  printf '%s' "$rev"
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

if [[ -e "$PENDING_FILE" ]]; then
  printf 'ERROR: interrupted operation marker exists at %s; inspect and reconcile before rollback:\n' "$PENDING_FILE" >&2
  cat "$PENDING_FILE" >&2 || true
  exit 1
fi

current_image="$(read_state_file "$CURRENT_FILE")" || \
  die "missing current release state file: $CURRENT_FILE"
previous_image="$(read_state_file "$PREVIOUS_FILE")" || \
  die "missing previous release state file: $PREVIOUS_FILE"

validate_digest_ref "$current_image"
validate_digest_ref "$previous_image"

if [[ "$current_image" == "$previous_image" ]]; then
  die "current and previous release coordinates are identical ($current_image); refusing no-op rollback"
fi

operation_completed=false
cleanup_on_exit() {
  local status=$?
  if [[ "$operation_completed" != "true" && -f "$PENDING_FILE" ]]; then
    printf 'interrupted_or_failed_at_utc=%s\nexit_code=%s\n' "$(date -u +%FT%TZ)" "$status" >> "$PENDING_FILE" || true
  fi
}

atomic_write "$PENDING_FILE" "$(printf 'operation=rollback\nfrom=%s\nto=%s\nstarted_at_utc=%s' "$current_image" "$previous_image" "$(date -u +%FT%TZ)")"
trap cleanup_on_exit EXIT

printf 'Pulling rollback target %s...\n' "$previous_image"
if ! docker pull "$previous_image"; then
  docker image inspect "$previous_image" >/dev/null 2>&1 || \
    die "failed to pull rollback target $previous_image and no local copy is cached"
  printf 'WARNING: registry pull failed; continuing with locally cached digest %s\n' "$previous_image" >&2
fi

prev_sha="$(get_oci_revision "$previous_image")"

printf 'Recreating delivery-api with previous digest %s (database volume preserved)...\n' "$previous_image"
DELIVERY_API_IMAGE="$previous_image" docker compose -p "$COMPOSE_PROJECT" up -d \
  --no-build --no-deps --force-recreate --wait --wait-timeout 120 delivery-api

api_id="$(docker compose -p "$COMPOSE_PROJECT" ps -q delivery-api)"
[[ -n "$api_id" ]] || die "delivery-api container is not running after rollback recreate"
active_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
[[ "$active_image" == "$previous_image" ]] || \
  die "active image mismatch after rollback: expected $previous_image, observed $active_image"

wait_for_proxy_ready || die "proxy /readyz did not become ready after rollback"

BASE_URL="$BASE_URL" EXPECTED_GIT_SHA="$prev_sha" bash "$APP_ROOT/scripts/smoke.sh"
COMPOSE_PROJECT_NAME="$COMPOSE_PROJECT" bash "$APP_ROOT/scripts/verify_runtime_contract.sh"
BASE_URL="$BASE_URL" DELIVERY_API_IMAGE="$previous_image" EXPECTED_GIT_SHA="$prev_sha" \
  bash "$APP_ROOT/scripts/regression.sh"

atomic_write "$PREVIOUS_FILE" "$current_image"
atomic_write "$CURRENT_FILE" "$previous_image"
rm -f -- "$PENDING_FILE"
operation_completed=true

printf 'PASS: rolled back delivery-api from %s to %s (git_sha=%s)\n' \
  "$current_image" "$previous_image" "$prev_sha"
