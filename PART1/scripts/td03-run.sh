#!/usr/bin/env bash
set -euo pipefail

source scripts/course-env.sh 2>/dev/null || true
source release.env

NET_NAME="td03-private"
VOL_DATA="td03-postgres-data"
VOL_SECRET="td03-postgres-secret"

POSTGRES_CONTAINER="postgres"
API_CONTAINER="delivery-api"

LABEL_FLAGS=(
  --label "course.lab=TD03plus"
  --label "course.environment=course-lab"
)

echo "==> Nettoyage des anciens conteneurs s'ils existent..."
docker rm -f "$POSTGRES_CONTAINER" "$API_CONTAINER" 2>/dev/null || true

echo "==> Lancement de PostgreSQL (Réseau privé, sans port public)..."
docker run -d \
  --name "$POSTGRES_CONTAINER" \
  --network "$NET_NAME" \
  "${LABEL_FLAGS[@]}" \
  --memory=512m \
  --cpus=1.0 \
  -e POSTGRES_DB="${POSTGRES_DB:-delivery_db}" \
  -e POSTGRES_USER="${POSTGRES_USER:-delivery_user}" \
  -e POSTGRES_PASSWORD_FILE="/run/secrets/pg_password" \
  -v "$VOL_DATA:/var/lib/postgresql/data" \
  -v "$VOL_SECRET:/run/secrets:ro" \
  -v "$(pwd)/db/init:/docker-entrypoint-initdb.d:ro" \
  "${POSTGRES_IMAGE:-postgres:16-alpine}"

echo "==> Attente de la disponibilité de PostgreSQL..."
until docker exec "$POSTGRES_CONTAINER" pg_isready -U "${POSTGRES_USER:-delivery_user}" -d "${POSTGRES_DB:-delivery_db}"; do
  sleep 1
done
echo "==> PostgreSQL est prêt !"

echo "==> Lancement de l'API Delivery (Réseau privé, sans port public)..."
docker run -d \
  --name "$API_CONTAINER" \
  --network "$NET_NAME" \
  "${LABEL_FLAGS[@]}" \
  --memory=256m \
  --cpus=0.5 \
  -e POSTGRES_HOST="postgres" \
  -e POSTGRES_PORT="5432" \
  -e POSTGRES_DB="${POSTGRES_DB:-delivery_db}" \
  -e POSTGRES_USER="${POSTGRES_USER:-delivery_user}" \
  -e POSTGRES_PASSWORD_FILE="/run/secrets/pg_password" \
  -v "$VOL_SECRET:/run/secrets:ro" \
  "$DELIVERY_API_IMAGE"

echo "==> Conteneurs démarrés avec succès."