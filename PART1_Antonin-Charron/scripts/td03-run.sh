#!/usr/bin/env bash
set -euo pipefail

. scripts/course-env.sh
. release.env

LAB_LABELS=(--label course.lab=TD03 --label course.environment=course-lab)

docker rm -f postgres delivery-api 2>/dev/null || true

echo "Démarrage de PostgreSQL..."
docker run -d \
  --name postgres \
  "${LAB_LABELS[@]}" \
  --network td03-private \
  --memory=512m \
  --cpus=1.0 \
  --pids-limit=100 \
  --restart=unless-stopped \
  -v td03-postgres-data:/var/lib/postgresql/data \
  -v "$(pwd)/db/init/001-schema.sql":/docker-entrypoint-initdb.d/001-schema.sql:ro \
  -v td03-postgres-secret:/run/secrets:ro \
  -e POSTGRES_DB=delivery \
  -e POSTGRES_USER=delivery \
  -e POSTGRES_PASSWORD_FILE=/run/secrets/db_password.txt \
  "${POSTGRES_IMAGE}"

echo "Attente de la disponibilité de PostgreSQL..."
until docker exec postgres pg_isready -U delivery -d delivery >/dev/null 2>&1; do
  sleep 1
done
echo "PostgreSQL est prêt !"

echo "Démarrage de Delivery API..."
docker run -d \
  --name delivery-api \
  "${LAB_LABELS[@]}" \
  --network td03-private \
  --memory=256m \
  --cpus=0.5 \
  --pids-limit=50 \
  --restart=unless-stopped \
  -v td03-postgres-secret:/run/secrets:ro \
  -e DB_HOST=postgres \
  -e DB_PORT=5432 \
  -e DB_NAME=delivery \
  -e DB_USER=delivery \
  -e POSTGRES_PASSWORD_FILE=/run/secrets/db_password.txt \
  "${DELIVERY_API_IMAGE}"

echo "Services opérationnels."