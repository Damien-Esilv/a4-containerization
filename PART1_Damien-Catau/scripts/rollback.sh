#!/usr/bin/env bash
set -Eeuo pipefail

pull_image() {
  local img="$1"
  if docker image inspect "$img" >/dev/null 2>&1; then
    return 0
  fi
  docker pull "$img" 2>/dev/null || docker pull --platform linux/amd64 "$img"
}

TARGET_IMAGE="${1:-}"
if [[ -z "$TARGET_IMAGE" && -f evidence/TD06/previous-release.env ]]; then
  TARGET_IMAGE="$(grep -E '^DELIVERY_API_IMAGE=' evidence/TD06/previous-release.env | head -n1 | cut -d= -f2- || true)"
fi

if [[ ! "$TARGET_IMAGE" =~ @sha256:[a-f0-9]{64}$ ]]; then
  echo "ERROR: no valid previous @sha256 digest found in evidence/TD06/previous-release.env or argument" >&2
  exit 64
fi

echo "==> Rolling back delivery-api to: $TARGET_IMAGE"
pull_image "$TARGET_IMAGE"

EXPECTED_GIT_SHA="$(docker inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$TARGET_IMAGE")"

printf 'DELIVERY_API_IMAGE=%s\n' "$TARGET_IMAGE" > release.env
if [[ -f .env ]]; then
  grep -v '^DELIVERY_API_IMAGE=' .env > .env.tmp || true
  printf 'DELIVERY_API_IMAGE=%s\n' "$TARGET_IMAGE" >> .env.tmp
  mv .env.tmp .env
else
  cp release.env .env
fi

docker compose -p docker-delivery up -d --no-build --force-recreate --no-deps delivery-api
sleep 2

export EXPECTED_GIT_SHA
if [[ ! "$EXPECTED_GIT_SHA" =~ ^[a-f0-9]{40}$ ]]; then
  unset EXPECTED_GIT_SHA
fi

./scripts/smoke.sh
./scripts/regression.sh

echo "==> Rollback verified and active: $TARGET_IMAGE"
