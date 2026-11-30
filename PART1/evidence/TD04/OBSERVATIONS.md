# TD04 — Compose Operations, Reverse Proxy and Incident Repair

## Step 1 — Turn the TD3 runtime into one Compose model
- Vérification préalable des labels des anciens conteneurs TD03 (`delivery-api`, `postgres`) et du réseau `td03-private`, puis suppression uniquement de ces conteneurs et de l'ancien réseau en conservant intactes les données et les secrets dans les volumes nommés `td03-postgres-data` et `td03-postgres-secret`.
- Complétion du fichier [`compose.yaml`](../../compose.yaml) avec les trois services (`postgres`, `delivery-api`, `proxy`), deux réseaux isolés (`edge` entre `proxy` et `delivery-api`, et `data` en mode `internal: true` entre `delivery-api` et `postgres`), les volumes externes TD03, les `healthcheck`, `depends_on` (`condition: service_healthy`), les budgets d'arrêt (`stop_grace_period`) et les limites CPU/RAM.
- Validation de la syntaxe et sauvegarde de la configuration résolue dans [`resolved-compose.yaml`](resolved-compose.yaml).

## Step 2 — Validate, start and record known-good behavior
- Démarrage de la stack via `docker compose --env-file release.env -p docker-delivery up -d`.
- Les trois conteneurs (`docker-delivery-postgres-1`, `docker-delivery-delivery-api-1`, `docker-delivery-proxy-1`) passent à l'état `Up (healthy)` ([`compose-ps.txt`](compose-ps.txt)).
- Seul le service `proxy` publie le port `127.0.0.1:8080:8080` sur l'hôte ; `delivery-api` (`8000/tcp`) et `postgres` (`5432/tcp`) restent strictement internes.

## Step 3 — Reproduce and diagnose the supplied proxy incident
- **Pourquoi un reverse proxy (explication générale) :** un *reverse proxy* (ici Nginx) est un serveur placé en façade devant les applications backend. Il reçoit les requêtes des clients et les transmet aux services internes. Ses principaux avantages sont :
  1. **Point d'entrée unique & isolation :** seul le proxy est exposé sur l'hôte (`127.0.0.1:8080`), ce qui protège l'API et la base de données de tout accès direct.
  2. **Sécurité & contrôle :** centralisation du chiffrement HTTPS/TLS, masquage des technologies internes (`server_tokens off`), filtrage des requêtes et limitation des timeouts.
  3. **Observabilité & routage :** journalisation unifiée des accès/erreurs (`access_log`, `error_log`), ajout d'en-têtes standard (`X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`) et capacité à répartir la charge (*load balancing*) si l'on multiplie les instances de l'API.
- **Incident reproduit :** les requêtes `GET /healthz` et `GET /readyz` sur `http://127.0.0.1:8080` renvoient `HTTP/1.1 503 Service Temporarily Unavailable` ([`proxy-503-before.txt`](proxy-503-before.txt)).
- **Cause identifiée :** dans [`nginx/nginx.conf`](../../nginx/nginx.conf), le bloc `location /` contenait volontairement `return 503;` et ne relayait pas le trafic vers `delivery-api:8000`.

## Step 4 — Repair the smallest justified part and replay
- Correction ciblée dans [`nginx/nginx.conf`](../../nginx/nginx.conf) :
  - Ajout d'un bloc `location /` avec `proxy_pass $api_upstream;` (`http://delivery-api:8000`), les en-têtes `Host` / `X-Real-IP` / `X-Forwarded-*` et des timeouts bornés (`proxy_connect_timeout 3s`, `proxy_read_timeout 10s`, `proxy_send_timeout 10s`).
  - Utilisation du résolveur DNS interne de Docker (`resolver 127.0.0.11 valid=10s ipv6=off;`) avec une variable `$api_upstream` : cela empêche Nginx de figer en cache l'adresse IP de `delivery-api` au démarrage et garantit que le proxy continue de fonctionner même après recréation du conteneur `delivery-api`.
- Validation de la syntaxe (`nginx -t`) et redémarrage du proxy : `/healthz`, `/readyz` et `/api/items` répondent `200 OK` via `127.0.0.1:8080`, et restent accessibles après `--force-recreate` de `delivery-api` (`proxy-healthz-after.txt`, `proxy-readyz-after.txt`, `proxy-readyz-after-recreate.txt`).

## Step 5 — Checkpoint & Note d'architecture

> **Note — Différence entre `Dockerfile` (Containerfile) et `compose.yaml` :**
> - **`Dockerfile` (ou `Containerfile`)** décrit **comment construire une seule image** : il part d'une image de base (`FROM`), installe les dépendances (`RUN`), copie le code (`COPY`), définit l'utilisateur (`USER`) et la commande de lancement (`ENTRYPOINT`). Il ne gère ni les réseaux entre services, ni les volumes persistants entre conteneurs.
> - **`compose.yaml`** décrit **comment faire tourner et connecter plusieurs conteneurs ensemble** à partir d'images déjà construites (ou à builder) : il orchestre les services (`postgres`, `delivery-api`, `proxy`), leurs réseaux isolés (`edge`, `data`), leurs volumes et secrets partagés, l'ordre de démarrage (`depends_on` + `healthcheck`), et les ports exposés sur l'hôte.
