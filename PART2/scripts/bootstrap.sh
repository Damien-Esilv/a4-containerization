#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PART2_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PART2_DIR}"

if [[ ! -f .env ]]; then
  cp .env.example .env
  echo "==> Created .env from .env.example"
fi

SECRET_VOLUME="paris-run-postgres-secret"
HELPER_IMAGE="postgres:16-alpine@sha256:1a66d744c1b459e13b05a8fca341da84cb63383e99ce262210efee5a319d4551"

if ! docker volume inspect "${SECRET_VOLUME}" >/dev/null 2>&1; then
  docker volume create "${SECRET_VOLUME}" >/dev/null
  echo "==> Created Docker volume ${SECRET_VOLUME}"
fi

docker run --rm \
  -v "${SECRET_VOLUME}:/run/secrets" \
  "${HELPER_IMAGE}" \
  sh -eu -c '
    if [ ! -s /run/secrets/pg_password ]; then
      head -c 32 /dev/urandom | od -An -tx1 | tr -d " \n" > /run/secrets/pg_password
      chmod 0444 /run/secrets/pg_password
      echo "==> Generated PostgreSQL secret in /run/secrets/pg_password (mode 0444)"
    else
      chmod 0444 /run/secrets/pg_password
      echo "==> Reusing existing PostgreSQL secret (mode 0444)"
    fi
  '

echo "==> Bootstrap complete. Start stack with: docker compose up -d --build"
