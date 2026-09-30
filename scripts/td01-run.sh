#!/bin/bash

# ==========================================
# Script pour lancer un conteneur d'exemple
# ==========================================

CONTAINER_NAME="td01-web"
IMAGE="nginx"
HOST_PORT="8080"

echo "Démarrage du conteneur ${CONTAINER_NAME}..."

docker run -d\
	--name "${CONTAINER_NAME}" \
	--label "course.lab=TD01" \
	--label "course.environment=course-lab" \
	-p "127.0.0.1:${HOST_PORT}:80" \
	"${IMAGE}"

# 3. Petit message de confirmation
echo "Conteneur lancé avec succès !"
