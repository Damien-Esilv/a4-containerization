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

BACKUP_FILE="backups/parisrun-backup.sql"
if [[ ! -f "${BACKUP_FILE}" ]]; then
  echo "Error: backup file ${BACKUP_FILE} does not exist." >&2
  exit 1
fi

echo "==> Restoring PostgreSQL backup..."
docker compose exec -T -e PGPASSWORD_FILE="/run/secrets/pg_password" postgres \
  psql -U "${POSTGRES_USER:-parisrun_user}" -d "${POSTGRES_DB:-parisrun_db}" < "${BACKUP_FILE}"

echo "==> Restore complete"
