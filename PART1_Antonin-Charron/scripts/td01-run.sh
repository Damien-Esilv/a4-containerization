#!/usr/bin/env bash
set -euo pipefail

# Déterminer la racine du projet quel que soit le dossier d'où est lancé le script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Charger les variables du cours si NGINX_IMAGE n'est pas déjà défini
if [ -z "${NGINX_IMAGE:-}" ]; then
  # shellcheck source=/dev/null
  . "${SCRIPT_DIR}/course-env.sh"
fi

# Lancement du conteneur
docker run -d \
  --name td01-web \
  --label course.lab=TD01 \
  --label course.environment=course-lab \
  --restart no \
  -p 127.0.0.1:8080:8080 \
  "$NGINX_IMAGE"
