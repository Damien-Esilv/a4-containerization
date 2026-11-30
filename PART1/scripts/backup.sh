#!/usr/bin/env bash
set -euo pipefail

source scripts/course-env.sh 2>/dev/null || true

BACKUP_DIR="evidence/TD03"
BACKUP_FILE="${BACKUP_DIR}/backup.sql"

mkdir -p "$BACKUP_DIR"

echo "==> Création de la sauvegarde PostgreSQL..."
docker exec -e PGPASSWORD_FILE="/run/secrets/pg_password" postgres \
  pg_dump -U "${POSTGRES_USER:-delivery_user}" -d "${POSTGRES_DB:-delivery_db}" > "$BACKUP_FILE"

echo "==> Sauvegarde réussie dans $BACKUP_FILE"
