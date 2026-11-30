#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PART2_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PART2_DIR}"

if [[ -f .env ]]; then
  set -a
  source .env
  set +a
fi

BACKUP_DIR="backups"
BACKUP_FILE="${BACKUP_DIR}/parisrun-backup.sql"
mkdir -p "${BACKUP_DIR}"

echo "==> Creating PostgreSQL backup..."
docker compose exec -T -e PGPASSWORD_FILE="/run/secrets/pg_password" postgres \
  pg_dump -U "${POSTGRES_USER:-parisrun_user}" -d "${POSTGRES_DB:-parisrun_db}" > "${BACKUP_FILE}"

echo "==> Backup saved to ${BACKUP_FILE}"
