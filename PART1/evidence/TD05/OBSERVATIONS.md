# TD05 — Container Security, SBOM and Hardening

## Step 1 — Name the threat and exact artifact
- **Artefact exact :** en sécurité, on ne valide pas un tag mutable vague, mais l'image immuable exacte identifiée par son empreinte cryptographique SHA-256 (`ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036` dans `release.env`), associée à son `Dockerfile` et son `compose.yaml`.
- **Modèle de menace (*Threat Model*) :** si un attaquant exploite une faille dans l'API Python ou dans Nginx, il pourrait tenter de :
  1. Modifier le code Python (`wsgi.py`, `app/`) ou déposer un fichier malveillant sur le disque du conteneur.
  2. Exploiter des *capabilities* Linux ou un binaire `setuid` pour obtenir une élévation de privilèges vers `root`.
  3. Prendre le contrôle complet de la machine hôte si le socket Docker (`/var/run/docker.sock`) était monté dans un conteneur.
- **Analyse statique du `Dockerfile` avec `hadolint` :** `hadolint` est un *linter* qui lit le `Dockerfile` ligne par ligne avant même la construction de l'image pour détecter les mauvaises pratiques (versions non épinglées, caches non nettoyés, absence d'utilisateur non-root, etc.). L'exécution sur `Dockerfile` n'a renvoyé aucune erreur ni aucun avertissement ([`hadolint.txt`](hadolint.txt)).

## Step 2 — Produce an SBOM and scan without a daemon socket
- **SBOM (*Software Bill of Materials*) :** c'est la « liste d'ingrédients » complète de l'image Docker au format standard JSON (CycloneDX), recensant chaque paquet Debian et chaque librairie Python avec sa version exacte. En cas de faille mondiale (type Log4j), le SBOM permet d'identifier immédiatement les images concernées sans inspecter les serveurs.
- **Scan avec `trivy` sans socket Docker :** `trivy` inspecte l'image exportée en archive (`docker save` → `--input /image.tar`) **sans jamais monter `/var/run/docker.sock`**, génère le SBOM ([`sbom-cyclonedx.json`](sbom-cyclonedx.json), `205K`) et compare les paquets à la base des CVE connues ([`trivy-vulns.txt`](trivy-vulns.txt), `79K`).
- **Résultat du scan :** `0` vulnérabilité dans tous les paquets Python (`flask`, `gunicorn`, `psycopg`, `werkzeug`, `jinja2`, `pip`, etc.) ; `61` vulnérabilités `HIGH` et `0` `CRITICAL` dans les paquets système de l'image de base `debian 13.7`.

## Step 3 — Build your hardening and test the permitted path
- **Durcissement appliqué dans [`compose.yaml`](../../compose.yaml)** sur `delivery-api` et `proxy` (hygiène de base *moindre privilège*, indépendante du scan Trivy) :
  - `read_only: true` : le système de fichiers interne des conteneurs est monté en lecture seule.
  - `tmpfs` avec `noexec,nosuid` sur `/tmp` (et `/var/cache/nginx` avec `uid=101,gid=101,mode=0755` pour que `nginx-unprivileged` puisse créer ses répertoires temporaires `client_temp` sans rendre le reste du disque modifiable).
  - `cap_drop: ["ALL"]` : suppression de toutes les *capabilities* noyau Linux.
  - `security_opt: ["no-new-privileges:true"]` : blocage de toute élévation de privilèges (`setuid`, `sudo`).
- **Vérification des chemins autorisés :** les trois services sont `Up (healthy)` ([`hardened-ps.txt`](hardened-ps.txt)), et `GET /healthz`, `GET /readyz`, `GET /api/items` sur `127.0.0.1:8080` renvoient tous `200 OK` ([`permitted-healthz.txt`](permitted-healthz.txt), [`permitted-readyz.txt`](permitted-readyz.txt), [`permitted-items.txt`](permitted-items.txt)).

## Step 4 — Prove a forbidden action fails for the intended reason
- Test d'écriture volontaire dans les conteneurs durcis :
  - `docker exec docker-delivery-delivery-api-1 touch /app/hack.txt` → `touch: cannot touch '/app/hack.txt': Read-only file system` ([`forbidden-write-api.txt`](forbidden-write-api.txt)).
  - `docker exec docker-delivery-proxy-1 touch /etc/hack.txt` → `touch: /etc/hack.txt: Read-only file system` ([`forbidden-write-proxy.txt`](forbidden-write-proxy.txt)).
- Les tentatives de modification du système de fichiers échouent donc exactement pour la raison attendue (`Read-only file system`).

## Step 5 — Triage, verify recovery and save
- **Triage des 61 CVE `HIGH` (0 `CRITICAL`) :**
  - **Dépendances applicatives Python :** `0` CVE — aucune action requise sur `requirements.txt`.
  - **Paquets OS Debian (`debian 13.7`) :**
    - Paquets marqués `fixed` (`apt`, `libpcre2-8-0`, `libzstd1`, `zlib1g`, `openssl` DTLS) : viennent de l'image de base `python:3.12-slim` figée par le manifeste du cours (`versions.env`). À mettre à jour lors du prochain rafraîchissement d'image de base approuvé.
    - Paquets marqués `affected` ou `fix_deferred` (`util-linux`/`bsdutils`/`mount`/`login`, `libsqlite3-0`, `libsystemd0`, `ncurses`, `libacl1`, `perl-base`) : aucun correctif Debian disponible à ce stade ; de plus, notre API n'utilise ni `mount`, ni `systemd`, ni `sqlite` (elle utilise PostgreSQL), et l'impact est fortement réduit par l'exécution non-root (`UID 10001`), `read_only: true`, `cap_drop: ALL` et `no-new-privileges:true`.
- **Reprise vérifiée :** l'ensemble de la stack redémarre et reste opérationnel avec le durcissement actif.
