#!/usr/bin/env bash
set -Eeuo pipefail

pull_image() {
  local img="$1"
  if docker image inspect "$img" >/dev/null 2>&1; then
    return 0
  fi
  docker pull "$img" 2>/dev/null || docker pull --platform linux/amd64 "$img"
}

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <registry/image@sha256:...>" >&2
  exit 64
fi

NEW_IMAGE="$1"
if [[ ! "$NEW_IMAGE" =~ @sha256:[a-f0-9]{64}$ ]]; then
  echo "ERROR: image coordinate must end with @sha256:<64-hex>" >&2
  exit 64
fi

mkdir -p evidence/TD06

PREVIOUS_IMAGE=""
if [[ -f release.env ]]; then
  PREVIOUS_IMAGE="$(grep -E '^DELIVERY_API_IMAGE=' release.env | head -n1 | cut -d= -f2- || true)"
fi
if [[ -n "$PREVIOUS_IMAGE" ]]; then
  printf 'DELIVERY_API_IMAGE=%s\n' "$PREVIOUS_IMAGE" > evidence/TD06/previous-release.env
fi

echo "==> Pulling candidate digest without building: $NEW_IMAGE"
pull_image "$NEW_IMAGE"

EXPECTED_GIT_SHA="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$NEW_IMAGE")"
echo "==> Candidate OCI revision: ${EXPECTED_GIT_SHA:-unknown}"

printf 'DELIVERY_API_IMAGE=%s\n' "$NEW_IMAGE" > release.env
if [[ -f .env ]]; then
  grep -v '^DELIVERY_API_IMAGE=' .env > .env.tmp || true
  printf 'DELIVERY_API_IMAGE=%s\n' "$NEW_IMAGE" >> .env.tmp
  mv .env.tmp .env
else
  cp release.env .env
fi

echo "==> Deploying delivery-api only..."
if ! docker compose -p docker-delivery up -d --no-build --force-recreate --no-deps delivery-api; then
  echo "ERROR: compose up failed" >&2
  if [[ -n "$PREVIOUS_IMAGE" ]]; then
    ./scripts/rollback.sh
  fi
  exit 1
fi

sleep 2
export EXPECTED_GIT_SHA
if [[ ! "$EXPECTED_GIT_SHA" =~ ^[a-f0-9]{40}$ ]]; then
  unset EXPECTED_GIT_SHA
fi

if ! ./scripts/smoke.sh; then
  echo "ERROR: smoke tests failed; rolling back..." >&2
  if [[ -n "$PREVIOUS_IMAGE" ]]; then
    ./scripts/rollback.sh
  fi
  exit 1
fi

echo "==> Deploy succeeded: $NEW_IMAGE"
