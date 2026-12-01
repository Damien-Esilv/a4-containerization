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

usage() {
  cat <<'USAGE' >&2
Usage:
  bash scripts/deploy.sh --initialize <ghcr.io/.../image@sha256:...>
  bash scripts/deploy.sh <ghcr.io/.../image@sha256:...>
USAGE
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

validate_digest_ref() {
  local ref="$1"
  [[ "$ref" =~ ^ghcr\.io/[a-z0-9._-]+(/[a-z0-9._-]+)+@sha256:[a-f0-9]{64}$ ]] || \
    die "immutable lowercase GHCR digest required (ghcr.io/<owner>/<repo>@sha256:<64-hex>), got: $ref"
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

verify_active_deployment() {
  local expected_image="$1"
  local expected_sha="$2"
  local api_id active_image

  api_id="$(docker compose -p "$COMPOSE_PROJECT" ps -q delivery-api)"
  [[ -n "$api_id" ]] || {
    printf 'ERROR: delivery-api container is not running\n' >&2
    return 1
  }
  active_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
  [[ "$active_image" == "$expected_image" ]] || {
    printf 'ERROR: active image mismatch: expected %s, observed %s\n' "$expected_image" "$active_image" >&2
    return 1
  }
  wait_for_proxy_ready || {
    printf 'ERROR: proxy /readyz did not become ready within timeout\n' >&2
    return 1
  }
  BASE_URL="$BASE_URL" EXPECTED_GIT_SHA="$expected_sha" bash "$APP_ROOT/scripts/smoke.sh"
  COMPOSE_PROJECT_NAME="$COMPOSE_PROJECT" bash "$APP_ROOT/scripts/verify_runtime_contract.sh"
}

activate_api_image() {
  local image_ref="$1"
  DELIVERY_API_IMAGE="$image_ref" docker compose -p "$COMPOSE_PROJECT" up -d \
    --no-build --no-deps --force-recreate --wait --wait-timeout 120 delivery-api
}

ensure_no_pending_operation() {
  if [[ -e "$PENDING_FILE" ]]; then
    printf 'ERROR: interrupted operation marker exists at %s; inspect and reconcile before retrying:\n' "$PENDING_FILE" >&2
    cat "$PENDING_FILE" >&2 || true
    exit 1
  fi
}

mode="deploy"
target_image=""
if (($# == 2)) && [[ "$1" == "--initialize" ]]; then
  mode="initialize"
  target_image="$2"
elif (($# == 1)) && [[ "$1" != -* ]]; then
  target_image="$1"
else
  usage
  exit 2
fi

validate_digest_ref "$target_image"
mkdir -p -- "$STATE_DIR"
ensure_no_pending_operation

operation_completed=false
cleanup_on_exit() {
  local status=$?
  if [[ "$operation_completed" != "true" && -f "$PENDING_FILE" ]]; then
    printf 'interrupted_or_failed_at_utc=%s\nexit_code=%s\n' "$(date -u +%FT%TZ)" "$status" >> "$PENDING_FILE" || true
  fi
}

if [[ "$mode" == "initialize" ]]; then
  if [[ -e "$CURRENT_FILE" ]]; then
    die "state already initialized at $CURRENT_FILE; refusing to overwrite with --initialize"
  fi
  if ! docker pull "$target_image"; then
    docker image inspect "$target_image" >/dev/null 2>&1 || \
      die "failed to pull $target_image and image is not present locally"
  fi
  target_sha="$(get_oci_revision "$target_image")"

  atomic_write "$PENDING_FILE" "$(printf 'operation=initialize\ntarget=%s\nstarted_at_utc=%s' "$target_image" "$(date -u +%FT%TZ)")"
  trap cleanup_on_exit EXIT

  current_api_id="$(docker compose -p "$COMPOSE_PROJECT" ps -q delivery-api || true)"
  current_running=""
  if [[ -n "$current_api_id" ]]; then
    current_running="$(docker inspect --format '{{.Config.Image}}' "$current_api_id")"
  fi
  if [[ "$current_running" != "$target_image" ]]; then
    activate_api_image "$target_image"
  fi

  verify_active_deployment "$target_image" "$target_sha"
  atomic_write "$CURRENT_FILE" "$target_image"
  rm -f -- "$PENDING_FILE"
  operation_completed=true
  printf 'PASS: initialized release state with %s (git_sha=%s)\n' "$target_image" "$target_sha"
  exit 0
fi

previous_image="$(read_state_file "$CURRENT_FILE")" || \
  die "release state not initialized ($CURRENT_FILE missing); run deploy.sh --initialize <P> first"
validate_digest_ref "$previous_image"

if [[ "$target_image" == "$previous_image" ]]; then
  die "candidate digest is identical to currently active digest $previous_image"
fi

printf 'Pulling approved candidate %s (no local build)...\n' "$target_image"
docker pull "$target_image"
target_sha="$(get_oci_revision "$target_image")"

atomic_write "$PENDING_FILE" "$(printf 'operation=deploy\nprevious=%s\ncandidate=%s\nstarted_at_utc=%s' "$previous_image" "$target_image" "$(date -u +%FT%TZ)")"
trap cleanup_on_exit EXIT

printf 'Activating candidate %s on delivery-api only...\n' "$target_image"
deploy_ok=true
if ! activate_api_image "$target_image"; then
  deploy_ok=false
elif ! verify_active_deployment "$target_image" "$target_sha"; then
  deploy_ok=false
fi

if [[ "$deploy_ok" != "true" ]]; then
  printf 'WARNING: candidate %s failed verification; attempting bounded recovery to %s...\n' "$target_image" "$previous_image" >&2
  if ! docker image inspect "$previous_image" >/dev/null 2>&1; then
    docker pull "$previous_image" || {
      printf 'status=recovery-failed-pull\n' >> "$PENDING_FILE"
      die "automatic recovery failed: could not pull previous image $previous_image"
    }
  fi
  prev_sha="$(get_oci_revision "$previous_image")"
  if activate_api_image "$previous_image" && verify_active_deployment "$previous_image" "$prev_sha"; then
    rm -f -- "$PENDING_FILE"
    operation_completed=true
    printf 'RECOVERED: restored known-good release %s after candidate failure\n' "$previous_image" >&2
    exit 1
  else
    printf 'status=recovery-failed-verify\n' >> "$PENDING_FILE"
    die "automatic recovery to $previous_image failed; inspect $PENDING_FILE and container state"
  fi
fi

atomic_write "$PREVIOUS_FILE" "$previous_image"
atomic_write "$CURRENT_FILE" "$target_image"
rm -f -- "$PENDING_FILE"
operation_completed=true
printf 'PASS: deployed %s (git_sha=%s); previous release %s retained\n' "$target_image" "$target_sha" "$previous_image"
