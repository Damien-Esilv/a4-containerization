# Architecture actuelle du projet & Foire aux questions (TD01 → TD05)

## 1. Architecture actuelle et communication entre composants

```text
[Client / Navigateur / curl]
        │  http://127.0.0.1:8080  (loopback uniquement, pas d'exposition 0.0.0.0)
        ▼
┌───────────────────────────────────────────────────────────┐
│  proxy (Nginx unprivileged · UID 101)                     │
│  - read_only: true, cap_drop: ALL, no-new-privileges      │
│  - tmpfs: /tmp, /var/cache/nginx (noexec, nosuid)         │
│  - resolver 127.0.0.11 (DNS Docker dynamique)             │
└───────────────────────────┬───────────────────────────────┘
                            │  Réseau privé : edge
                            ▼
┌───────────────────────────────────────────────────────────┐
│  delivery-api (Python / Gunicorn · UID 10001)             │
│  - Aucun port publié sur l'hôte (expose 8000 interne)     │
│  - read_only: true, cap_drop: ALL, no-new-privileges      │
│  - tmpfs: /tmp (noexec, nosuid)                           │
│  - Monte td03-postgres-secret en :ro (/run/secrets)       │
└───────────────────────────┬───────────────────────────────┘
                            │  Réseau privé : data (internal: true)
                            ▼
┌───────────────────────────────────────────────────────────┐
│  postgres (PostgreSQL 16 Alpine · UID 999)                │
│  - Aucun port publié sur l'hôte                           │
│  - Seul conteneur en lecture-écriture sur les données     │
│  - Monte td03-postgres-secret en :ro (/run/secrets)       │
└───────────────┬───────────────────────────────────────────┘
                │  Montage disque direct (pas un réseau)
                ▼
     [Volume : td03-postgres-data]        [Hôte : evidence/TD03/backup.sql]
      (/var/lib/postgresql/data)           (Backup SQL externe au volume)
```

### Résumé des flux
- **Entrée unique :** tout passe par `proxy` sur `127.0.0.1:8080`. Ni `delivery-api` ni `postgres` n'ont de port publié sur la machine hôte (`PortBindings: {}`).
- **Deux réseaux isolés :** `edge` (`proxy` ↔ `delivery-api`) et `data` (`delivery-api` ↔ `postgres`, `internal: true`). `proxy` ne peut jamais contacter `postgres` directement.
- **Stockage séparé :** `delivery-api` ne touche pas au disque pour les données ; il envoie des requêtes SQL sur `postgres:5432` et seul `postgres` écrit dans le volume `td03-postgres-data`.

---

## 2. Questions techniques et réponses (TD03 → TD05)

### TD03 — Réseau privé, volumes, secrets et backups
1. **Pourquoi `delivery-api` n'a pas besoin du volume `td03-postgres-data`, et quelle est la différence entre réseau et volume ?**
   - `delivery-api` ne lit jamais les fichiers bruts de la base : elle communique avec PostgreSQL via le réseau privé en utilisant le DNS interne (`postgres:5432`).
   - Seul `postgres` monte le volume nommé `td03-postgres-data` sur `/var/lib/postgresql/data` pour lire et modifier les fichiers de la base, ce qui permet aux données de survivre à `docker rm` et à la recréation du conteneur.

2. **Où est stocké le mot de passe, comment est-il géré et pourquoi est-ce sécurisé ?**
   - Il est stocké dans le fichier `pg_password` à l'intérieur du volume Docker `td03-postgres-secret` (jamais dans Git ni dans l'image).
   - Il est monté en lecture seule (`:ro`) sur `/run/secrets/pg_password` dans `postgres` (`UID 999`) et `delivery-api` (`UID 10001`), avec les droits `0444`.
   - Il est transmis par **chemin de fichier** (`POSTGRES_PASSWORD_FILE=/run/secrets/pg_password`) et non en clair dans une variable d'environnement : il reste donc invisible dans `docker inspect` et les logs.

3. **Pourquoi la backup ne doit-elle pas être stockée dans le même volume que les données (`td03-postgres-data`) ?**
   - Si la backup était dans `td03-postgres-data`, un `docker volume rm` ou une corruption du volume détruirait à la fois la base **et** la sauvegarde.
   - La backup est un fichier SQL (`evidence/TD03/backup.sql` généré par `pg_dump` via `scripts/backup.sh`) stocké **en dehors** du volume, sur l'hôte (et en production, sur un stockage distant comme S3/Azure Blob).

4. **Pourquoi `docker inspect ...PortBindings` renvoie `{}` sur `postgres` et `delivery-api` ?**
   - `{}` signifie qu'aucun port n'est publié sur l'hôte : les conteneurs tournent bien, mais restent strictement isolés sur leur réseau privé.

---

### TD04 — Reverse Proxy Nginx & Compose
5. **Qu'est-ce qu'un reverse proxy, pourquoi le placer devant l'API et quels sont ses avantages ?**
   - C'est un serveur frontal (Nginx) qui reçoit les requêtes des clients et les relaie vers l'API interne.
   - Avantages : point d'entrée unique, isolation des services internes, centralisation des logs/headers/timeouts/TLS, masquage de la stack interne (`server_tokens off`), et résolution DNS dynamique (`resolver 127.0.0.11`) pour survivre à la recréation de `delivery-api`.

6. **Quelle est la différence entre `Dockerfile` (Containerfile) et `compose.yaml` ?**
   - **`Dockerfile`** : recette de construction d'**une seule image** (OS de base, dépendances, utilisateur `UID 10001`, `ENTRYPOINT`).
   - **`compose.yaml`** : plan d'orchestration pour faire tourner **plusieurs conteneurs ensemble** (réseaux `edge`/`data`, volumes, secrets, `healthcheck`, `depends_on`, ports publiés).

7. **Pourquoi `127.0.0.1:8080` est-il strictement local (vs `0.0.0.0`) et comment vérifier que seul `proxy` expose un port ?**
   - `127.0.0.1` (loopback) ne sort jamais de la machine hôte, alors que `0.0.0.0` écoute sur toutes les interfaces réseau (Wi-Fi/Ethernet/Internet).
   - Vérification : `docker compose -p docker-delivery port proxy 8080` renvoie `127.0.0.1:8080`, tandis que `delivery-api` et `postgres` ont `PortBindings: {}`.

---

### TD05 — Sécurité, Trivy et durcissement (`read_only`)
8. **Pourquoi relancer `trivy image` après avoir durci `compose.yaml` affiche toujours les mêmes 61 failles `HIGH` ?**
   - `trivy image` inspecte les paquets **à l'intérieur de l'image** (OS Debian 13.7), alors que `compose.yaml` durcit **l'exécution du conteneur**. Le durcissement (`read_only`, `cap_drop: ALL`, `no-new-privileges`) est une hygiène systématique (*moindre privilège*) pour limiter les dégâts si une faille était exploitée.

9. **Pourquoi le proxy ne suffit-il pas à protéger `delivery-api` ?**
   - Le proxy doit laisser passer les requêtes HTTP légitimes (`POST /api/items`, etc.). Si un attaquant exploite une faille dans une route autorisée ou une librairie Python, sa requête traverse le proxy normalement et exécute du code *dans* `delivery-api`. Les options de durcissement du conteneur constituent alors le 2ᵉ mur de défense.

10. **Comment un utilisateur peut-il modifier la base de données si `delivery-api` est en `read_only: true` ?**
    - Seuls `delivery-api` (le code Python) et `proxy` (Nginx) sont en `read_only: true`. `postgres` reste en lecture-écriture sur `td03-postgres-data`.
    - Quand un client passe une commande, `delivery-api` n'écrit rien sur son disque : elle envoie une requête SQL (`INSERT ...`) par le réseau à `postgres:5432`, et c'est `postgres` qui écrit sur son volume.

11. **Exemple concret d'attaque Python et comment `read_only: true` protège contre elle :**
    - **Scénario d'attaque :** un attaquant exploite une faille d'exécution de code à distance (RCE) ou d'écriture arbitraire de fichier dans l'API Python (par exemple via un payload JSON piégé sur une route `POST` ou une vulnérabilité dans une librairie) pour tenter de modifier `/app/wsgi.py` (y injecter une porte dérobée) ou de télécharger et lancer un malware/cryptomineur sur le disque du conteneur.
    - **Protection apportée par `read_only: true` (+ `tmpfs` `noexec,nosuid` sur `/tmp`) :** toute écriture dans `/app`, `/etc` ou `/usr` échoue immédiatement (`Read-only file system`). Même si l'attaquant écrit dans `/tmp`, l'option `noexec` empêche d'y exécuter un programme. *(Note : `read_only: true` n'empêche pas un crash en mémoire comme une exception non gérée, mais il empêche toute corruption persistante du code ou installation de malware dans le conteneur.)*

---

### TD06 — Pipeline CI/CD, digest, déploiement et rollback
12. **Que fait exactement la CI (GitHub Actions) et à quoi sert le digest `@sha256:...` ?**
    - La CI exécute d'abord `pytest` et `hadolint` (si ça échoue, elle s'arrête). Ensuite, elle construit l'image et la pousse sur GHCR avec un tag Git et un **digest immuable (`@sha256:...`)**, puis lance Trivy et génère le SBOM.
    - Même publiée, une image candidate n'est **pas approuvée** tant que les contrôles de sécurité et d'inspection n'ont pas réussi. Le digest garantit qu'on déploie en production **exactement** le binaire validé par la CI (impossible à écraser, contrairement à un tag `:latest`).

13. **Pourquoi met-on le digest dans `release.env` ? L'image possède-t-elle `release.env` ?**
    - **Non.** Le `Dockerfile` ne copie que `requirements.txt`, `wsgi.py` et `app/`. L'image ne contient ni `release.env` ni `compose.yaml`.
    - `release.env` (et `.env`) reste sur la machine de déploiement : `compose.yaml` y lit `DELIVERY_API_IMAGE` pour savoir quel digest exact télécharger depuis GHCR et lancer.

14. **Quelle est la différence entre `Dockerfile`, image et conteneur (et pourquoi ne pas juste télécharger le `Dockerfile` en prod) ?**
    - **`Dockerfile`** = la recette texte.
    - **Image (`@sha256:...`)** = le résultat déjà compilé et figé : elle **contient déjà tout** (Debian + Python 3.12 + librairies `pip` + code applicatif). Au démarrage, le conteneur **ne télécharge rien** sur Internet.
    - **Conteneur** = l'instance vivante lancée en mémoire à partir de l'image.
    - On déploie l'image (et pas le `Dockerfile`) pour garantir la reproductibilité au bit près et éviter de dépendre d'Internet, de PyPI ou d'outils de compilation sur le serveur de production.

15. **À quoi sert `compose.yaml` par rapport à tout ça ?**
    - C'est l'orchestrateur qui lance et relie tous les conteneurs ensemble (`proxy`, `delivery-api`, `postgres`), crée leurs réseaux (`edge`, `data`), monte les volumes/secrets et applique les règles de durcissement.

16. **D'où vient la panne simulée au Step 5 et quelle est la différence entre `backup.sh`/`restore.sh` (TD03) et `rollback.sh` (TD06) ?**
    - Même après avoir passé les tests unitaires de la CI, une nouvelle version de l'image peut provoquer une **régression** en production (route qui casse, bug d'intégration avec la base, etc.).
    - **TD03 (`backup.sh` / `restore.sh`)** protège **les données** (la base PostgreSQL).
    - **TD06 (`rollback.sh`)** protège **le code / l'application** : il rebascule `release.env` et `delivery-api` vers l'ancien digest sain en quelques secondes, sans toucher au volume de données `td03-postgres-data`.

17. **Qu'est-ce que GHCR et comment `deploy.sh` vérifie-t-il l'image ?**
    - **GHCR (`ghcr.io`)** est le registre d'images Docker hébergé par GitHub.
    - `deploy.sh` reçoit le `@sha256:...` produit par la CI, exécute `docker pull` (Docker recalcule localement le SHA-256 de l'image téléchargée et refuse si un seul bit diffère), vérifie le label OCI `org.opencontainers.image.revision`, met à jour `release.env`/`.env`, déploie uniquement `delivery-api` avec `--no-build`, puis lance `smoke.sh` (avec rollback automatique en cas d'échec).

18. **Subtilité : que se passe-t-il si on télécharge une image déjà faite sur Internet sans passer par notre CI ?**
    - Avec un **tag** seul (`docker pull python:3.12-slim`), on n'a aucune garantie que le tag n'a pas changé ou été remplacé sur le registre depuis hier.
    - En **épinglant le `@sha256:...`** officiel de l'image tierce (comme dans `versions.env` et `compose.yaml` pour `postgres` et `nginx`), Docker recalcule le SHA-256 localement et garantit l'identité exacte de l'image, même sans notre CI.
