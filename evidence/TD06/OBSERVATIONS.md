# TD06 — Delivery Pipeline, CI/CD, Digest Promotion and Rollback

## Step 1 — Record the known-good release and finish safe runbooks
- Sauvegarde de la version saine actuelle dans [`known-good-release.env`](known-good-release.env) (`ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036`).
- Validation de la stack en direct avant toute modification :
  - [`known-good-smoke.txt`](known-good-smoke.txt) : `PASS: liveness, readiness, and release-identity checks succeeded`.
  - [`known-good-regression.txt`](known-good-regression.txt) : `PASS: regression, isolation, and release-identity checks succeeded`.
  - [`known-good-version.txt`](known-good-version.txt) : `/version` répond `200 OK`.
- Finalisation des scripts [`scripts/deploy.sh`](../../scripts/deploy.sh), [`scripts/rollback.sh`](../../scripts/rollback.sh) et [`scripts/regression.sh`](../../scripts/regression.sh).

### Fonctionnement détaillé de `scripts/deploy.sh`
1. Sauvegarde l'ancien digest sain de `release.env` dans `evidence/TD06/previous-release.env` (pour pouvoir faire un rollback).
2. Exécute `docker pull <image>@sha256:...` **sans rien rebuilder** : Docker télécharge les couches depuis GHCR, **recalcule localement le hash SHA-256** et vérifie qu'il est strictement égal au `@sha256:...` demandé. Si un seul bit a changé, le pull échoue immédiatement.
3. Lit le label OCI `org.opencontainers.image.revision` dans l'image téléchargée (`EXPECTED_GIT_SHA`) pour connaître le commit exact embarqué.
4. Met à jour `release.env` et `.env` avec le nouveau digest, puis lance `docker compose --env-file release.env -p docker-delivery up -d --no-build --force-recreate --no-deps delivery-api` (Compose démarre l'image locale déjà vérifiée sans toucher à `postgres` ni au volume `td03-postgres-data`).
5. Lance `scripts/smoke.sh` (qui vérifie `/healthz`, `/readyz` et que `/version` renvoie bien le même `git_sha`) ; en cas d'échec, `deploy.sh` appelle automatiquement `scripts/rollback.sh`.

## Step 2 — Make CI validate and publish one candidate
- **Qu'est-ce que GHCR (*GitHub Container Registry*, `ghcr.io`) ?**
  - C'est l'équivalent de GitHub (ou Docker Hub) **spécialisé pour stocker les images Docker**, directement lié au dépôt `Damien-Esilv/a4-containerization`.
- **Étapes détaillées du workflow [`.github/workflows/container-delivery.yml`](../../.github/workflows/container-delivery.yml) :**
  1. **Job `validate` :** récupère le code (`actions/checkout`), installe les dépendances Python avec `--require-hashes`, lance `pytest` puis audite le `Dockerfile` avec `hadolint`. Si une étape échoue, la CI s'arrête immédiatement.
  2. **Job `build-publish` (sur `push` uniquement, avec `packages: write`) :** se connecte à `ghcr.io` avec `GITHUB_TOKEN`, construit l'image en injectant `GIT_SHA=${{ github.sha }}` et `SOURCE_URL`, et la pousse sur GHCR avec le tag du commit et un **digest immuable (`@sha256:...`)**.
  3. **Contrôle sécurité & SBOM :** scanne le digest exact avec `trivy` (`--severity CRITICAL --exit-code 1` : bloque si une faille critique apparaît) et génère le SBOM `sbom-cyclonedx.json` en artefact CI. La CI ne se connecte jamais en SSH et ne déploie jamais elle-même.
- **Subtilité importante — Et si on télécharge une image déjà faite sur Internet (sans notre CI) ?**
  - Si on fait simplement `docker pull python:3.12-slim` (un **tag** mutable, sans `@sha256:...`), Docker demande au registre quel digest correspond à ce tag au moment du téléchargement : il vérifie l'intégrité du transfert réseau, **mais pas que le tag n'a pas été modifié ou remplacé** depuis la veille.
  - C'est pour ça que même pour les images publiques tierces (`python:3.12-slim`, `postgres:16-alpine`, `nginxinc/nginx-unprivileged:1.29-alpine` dans `versions.env` et `compose.yaml`), on **épingle le `@sha256:...`** officiel relevé lors du choix de l'image : ainsi `docker pull` vérifie le SHA-256 localement contre ce digest figé, exactement comme pour notre propre image CI.
- Push effectué sur `main` (`62b349b`) pour déclencher le workflow `Container delivery`.

## Step 3 — Inspect the CI artifact and obtain digest-specific approval
- Workflow `Container delivery` passé au vert (`validate` : `pytest` + `hadolint` OK ; `build-publish` : image poussée sur GHCR, scan Trivy `CRITICAL` sans erreur, artefact SBOM `delivery-api-sbom` généré).
- Digest approuvé pour le commit `cfefc456e5955da51a3df4eeb78a395e22c12170` :
  `ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:d7e99a010c91a398e85c43ea73c16650dc5c7da0ef6543b8ebad99afe6a1b064`

## Step 4 — Deploy that digest and test the live service
- Exécution de `./scripts/deploy.sh` avec ce digest exact ([`deploy.txt`](deploy.txt)) :
  - Pull du digest sans rebuilder sur place.
  - Mise à jour atomique de `release.env` et `.env`, puis redémarrage uniquement de `delivery-api` (`0.5s`–`0.8s`) sans toucher à `postgres` ni à `proxy`.
  - `scripts/smoke.sh` → `PASS: liveness, readiness, and release-identity checks succeeded`.
  - `GET http://127.0.0.1:8080/version` → `{"application":"delivery-api","environment":"course-lab","git_sha":"cfefc456e5955da51a3df4eeb78a395e22c12170","version":"1.0.0"}` ([`deployed-version.txt`](deployed-version.txt)).

## Step 5 — Inject a safe regression and execute rollback
- Simulation d'une régression avec `EXPECTED_GIT_SHA=0000... ./scripts/regression.sh` : le contrôle échoue comme attendu ([`regression-failure.txt`](regression-failure.txt)).
- Exécution de [`scripts/rollback.sh`](../../scripts/rollback.sh) ([`rollback.txt`](rollback.txt)) : rebascule immédiate de `delivery-api` vers le digest précédent enregistré dans `previous-release.env`, sans perte de données dans PostgreSQL (`td03-postgres-data`).
- Redéploiement final sur le digest sain `cfefc456...` (`sha256:d7e99a01...`) : `smoke.sh` et `regression.sh` passent tous les deux (`PASS`).

