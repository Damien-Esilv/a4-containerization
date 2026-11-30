CONTAINER_NAME="td02-api"
# Utilise la variable locale ou prend l'image par défaut qu'on a construite
IMAGE='delivery-api:9d0ada777a95a79afd1c82a4bb16410d37b943be'
HOST_PORT="8080"

echo "Démarrage du conteneur ${CONTAINER_NAME}..."

docker run -d \
    --name "${CONTAINER_NAME}" \
    -p 127.0.0.1:${HOST_PORT}:8000 \
    --env POSTGRES_PASSWORD=unused-td02-placeholder \
    --label td02=true \
    "${IMAGE}"

echo "Conteneur ${CONTAINER_NAME} lancé avec succès sur le port ${HOST_PORT} !"