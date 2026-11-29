#!/usr/bin/env bash
set -euo pipefail

source scripts/course-env.sh 2>/dev/null || true

BACKUP_FILE="evidence/TD03/backup.sql"

if [ ! -f "$BACKUP_FILE" ]; then
  echo "Erreur: Le fichier de sauvegarde $BACKUP_FILE n'existe pas."
  exit 1
fi

echo "==> Restauration de la sauvegarde dans PostgreSQL..."
docker exec -i -e PGPASSWORD_FILE="/run/secrets/pg_password" postgres \
  psql -U "${POSTGRES_USER:-delivery_user}" -d "${POSTGRES_DB:-delivery_db}" < "$BACKUP_FILE"

echo "==> Restauration réussie !"