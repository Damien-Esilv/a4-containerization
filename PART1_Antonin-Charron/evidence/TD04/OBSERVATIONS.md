# TD04 — Rapport d'incident et validation de l'architecture Compose

## 1. Contexte initial et référence fonctionnelle
- **Horodatage initial de l'incident (UTC) :** `2026-10-02T14:18:22Z` (consigné dans `evidence/TD04/incident-start.txt`).
- **Révision Git nominale (*Known-Good SHA*) :** `d06cea538513434220e855c38c77a9bdc5100a2f` (commit `td4: define Compose stack`, consigné dans `evidence/TD04/known-good-sha.txt`).
- **Modèle Compose résolu :** Validé sans erreur par `docker compose -p docker-delivery config` et sauvegardé dans `evidence/TD04/resolved-compose.yaml` (3 services : `proxy`, `delivery-api`, `postgres`, avec reprise des volumes externes `td03-postgres-data` et `td03-postgres-secret`).
- **Identité immuable de l'image API :** `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03` (conforme à `release.env` et vérifiée via `evidence/TD04/api-image-digest.txt` et `evidence/TD04/ps-healthy.txt`).
- **Marqueur persistant TD03 (baseline) :** Enregistrement `{"created_at":"Fri, 02 Oct 2026 11:46:06 GMT","id":34,"name":"api-synthetic-item"}` vérifié intact avant incident (`evidence/TD04/baseline-item.json`).
- **État nominal initial :** `/healthz` (`evidence/TD04/healthz.txt`), `/readyz` (`evidence/TD04/readyz.txt`) et `/version` (`evidence/TD04/version.txt`, `git_sha: 2e1153808bc4cbf5f92e89ed547cb45092e54f29`, `version: 0.2.0`) répondaient tous en `HTTP 200 OK`.

## 2. Détection du dysfonctionnement (avant toute réparation)
- **Symptôme externe :** La requête `GET http://127.0.0.1:8080/healthz` a renvoyé un code **`HTTP 502`** (*Bad Gateway*) au lieu du code `200` attendu.
- **Traces enregistrées avant intervention :**
  - Code HTTP : `502` (`evidence/TD04/incident-status.txt`).
  - Corps de la réponse : page d'erreur Nginx `502 Bad Gateway` de 157 octets (`evidence/TD04/incident-body.txt`).
  - État des conteneurs : `docker compose ps --all` montre `delivery-api` et `postgres` en statut `Up (healthy)` (`evidence/TD04/incident-ps.txt`).
  - Journal du proxy (`evidence/TD04/incident-proxy-logs.txt`) :
    - `2026/10/02 14:18:27 [error] 30#30: *1 connect() failed (111: Connection refused) while connecting to upstream, client: 172.18.0.1, server: , request: "GET /healthz HTTP/1.1", upstream: "http://172.18.0.3:8001/healthz", host: "127.0.0.1:8080"`
  - Différentiel de configuration (`evidence/TD04/proxy-diff.txt`) : changement de `proxy_pass http://delivery-api:8000;` vers `proxy_pass http://delivery-api:8001;` dans `nginx/nginx.conf`.

## 3. Diagnostics internes préalables
Avant toute modification ou réparation, des vérifications ciblées ont permis d'isoler la couche défaillante :
1. **Disponibilité PostgreSQL :** `pg_isready -U delivery -d delivery` renvoie `/var/run/postgresql:5432 - accepting connections` (`evidence/TD04/incident-postgres-check.txt`).
2. **Disponibilité directe de l'API :** Une requête interne vers `http://delivery-api:8000/healthz` depuis un conteneur pair sur le réseau Compose renvoie `HTTP/1.1 200 OK` avec `{"application":"delivery-api","status":"ok"}` (`evidence/TD04/incident-internal-api-check.txt`).
3. **Journaux applicatifs :** `evidence/TD04/incident-api-logs.txt` ne montre aucune erreur, crash Gunicorn ou exception non gérée.

## 4. Hypothèses concurrentes et cause confirmée
- **Hypothèse A (Écartée) — Défaillance de l'API ou perte de connectivité PostgreSQL :** Invalidée par les sondes internes : `delivery-api` écoute bien sur le port `8000` et répond `200 OK`, et `postgres` accepte les connexions sur le port `5432`.
- **Hypothèse B (Écartée) — Panne de résolution DNS interne Docker :** Invalidée par le journal Nginx qui résout correctement le nom `delivery-api` vers son IP interne (`172.18.0.3`), mais échoue sur la connexion TCP au port `8001`.
- **Hypothèse C (Confirmée) — Erreur de port amont (*wrong upstream*) dans la configuration du reverse proxy :** Prouvée de manière convergente par `evidence/TD04/incident-proxy-logs.txt` (`upstream: "http://172.18.0.3:8001/healthz"`, `111: Connection refused`) et `evidence/TD04/proxy-diff.txt` (`proxy_pass http://delivery-api:8001;` au lieu du port `8000` exposé par Gunicorn).

## 5. Remédiation minimale et rejeu des vérifications
- **Réparation chirurgicale :** Correction unique de la ligne `proxy_pass` dans `nginx/nginx.conf` pour rétablir `proxy_pass http://delivery-api:8000;`.
- **Périmètre minimal de redéploiement :** Recréation **uniquement** du service `proxy` via `docker compose -p docker-delivery up --detach --no-build --no-deps --force-recreate --wait --wait-timeout 120 proxy`. Les conteneurs `delivery-api` et `postgres` ainsi que les volumes nommés `td03-postgres-data` et `td03-postgres-secret` sont restés en ligne et intacts (`evidence/TD04/ps-final.txt` confirme un uptime d'environ 1h pour l'API et PostgreSQL contre 3 min pour le proxy).
- **Résultats post-réparation (rejeu exact) :**
  - `GET http://127.0.0.1:8080/healthz` : `HTTP 200` (`evidence/TD04/repaired-status.txt`) et corps `{"application":"delivery-api","status":"ok"}` (`evidence/TD04/repaired-body.json`).
  - `GET http://127.0.0.1:8080/readyz` : `{"dependency":"postgres","status":"ready"}` (`evidence/TD04/repaired-ready.json`).
  - `GET http://127.0.0.1:8080/version` : `{"application":"delivery-api","environment":"course-lab","git_sha":"2e1153808bc4cbf5f92e89ed547cb45092e54f29","version":"0.2.0"}` (`evidence/TD04/repaired-version.json`).
  - Exposition réseau vérifiée : seul le proxy est lié en boucle locale `127.0.0.1:8080` (`evidence/TD04/proxy-port.txt`) ; API et PostgreSQL ont des `PortBindings` vides `{}` (`evidence/TD04/audit-results.txt`).
  - Non-régression de persistance : `bash scripts/regression.sh` confirme la lecture intacte de l'item TD03 `id=34` (`api-synthetic-item`) à travers le proxy (`evidence/TD04/regression-check.txt` et `evidence/TD04/audit-results.txt`).

## 6. Périmètre et limites de l'exercice
Cet exercice a démontré l'orchestration Compose à 3 services, le diagnostic différentiel avant intervention, la réparation minimale d'un composant et la préservation des données persistantes. En revanche, il n'a **pas** testé :
- Le durcissement moindre privilège (*least privilege* : `read_only`, `cap_drop: ALL`, `no-new-privileges`, séparation en réseaux `edge`/`data` distincts et proxy non-root épinglé par digest), qui relève du **TD05**.
- La haute disponibilité, la redondance multi-instances ou le basculement automatique (*failover*) du proxy ou du backend.
- La tenue en charge concurrente ou la protection contre le déni de service (rate limiting).
- Le chiffrement TLS/HTTPS en terminaison de proxy (port 443).
- Une corruption physique ou une perte des volumes de données sous-jacents.
