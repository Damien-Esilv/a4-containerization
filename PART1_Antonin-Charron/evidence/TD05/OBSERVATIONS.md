# TD05 — Observations : Durcissement moindre privilège et contrôle de la chaîne d'approvisionnement

## 1. Métadonnées d'exécution et identité de l'artefact
- **Horodatage UTC de capture :** `2026-12-01T10:31:42Z` (`evidence/TD05/image-under-review.txt`), scan Trivy exécuté à `2026-12-01T10:32:06Z` – `2026-12-01T10:32:40Z` (`evidence/TD05/trivy-stderr.txt`).
- **Environnement Docker :** Docker Desktop `4.92.0` — Docker Engine `29.8.0` (API `1.56`, `linux/amd64`, démon *rootful* dans WSL2 Ubuntu).
- **Digest immuable scanné et exécuté :**
  `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`
  - Vérifié strictement identique entre `release.env`, `evidence/TD05/scanned-digest.txt` et `.Config.Image` du conteneur `delivery-api` en fonctionnement.
- **Validation baseline (avant durcissement) :** `scripts/smoke.sh` (`PASS`, `evidence/TD05/before-smoke.txt`) et `scripts/regression.sh` (`id=34`, `api-synthetic-item`, `evidence/TD05/before-regression.txt`) réussis.

---

## 2. Modèle de menaces, SBOM et scan de vulnérabilités (sans socket Docker)
- **Modèle de menaces :** Rédigé dans `evidence/TD05/THREAT_MODEL.md` (6 actifs couverts : démon Docker, réseau base de données, fichier secret, système de fichiers API/proxy, identité d'image, dépendance runtime ; chemins d'attaque, contrôles, tests de réfutation et arbitrages).
- **Méthode de scan isolée :** L'image a été exportée via `docker image save` dans un répertoire temporaire puis montée en lecture seule (`readonly`) dans le conteneur Trivy épinglé (`aquasec/trivy:0.73.0@sha256:4bbf3824d974b70f27631005e2e6194d4d8fbd6e72c4a9e04cf521e25c5cb07f`). Le socket `/var/run/docker.sock` n'a **jamais** été monté.
- **Statut de la base de vulnérabilités Trivy (`evidence/TD05/trivy-stderr.txt`) :**
  - Téléchargement réussi depuis `mirror.gcr.io/aquasec/trivy-db:2` (`139.81 MiB`, `2026-12-01T10:32:39Z`, `Artifact successfully downloaded`).
  - OS détecté : `debian 13.7` (`87` paquets système) + `1` cible Python (`13` paquets PyPI).
- **Empreintes SHA-256 vérifiées (`evidence/TD05/scanner-artifacts.sha256`) :**
  - `evidence/TD05/sbom.cdx.json` (CycloneDX `1.7`, `101` composants) : `8d320cbfacde9651a781c91380f6ab2c49b4dcff66234c641e848c9609378851`
  - `evidence/TD05/vulnerabilities.json` : `1fd70787a3c99a724062bd7e0fba15096d700b79a911288adf7c2ee36dad1a1e`
  - Vérification `sha256sum --check evidence/TD05/scanner-artifacts.sha256` : **OK**.
- **Résultats observés et décision de triage (`evidence/TD05/TRIAGE.md`) :**
  - Décompte brut non filtré : `0 CRITICAL`, `61 HIGH` (**18 CVE uniques**, toutes côté OS Debian ; **0** `HIGH`/`CRITICAL` sur les dépendances PyPI), `143 MEDIUM`, `94 LOW`, `14 UNKNOWN`.
  - **Décision de triage principale (CVE corrigibles) :** Pour les 5 CVE `HIGH` disposant d'un correctif Debian (notamment `CVE-2026-85091` sur `zlib1g`, `CVE-2026-84782` sur `openssl`/`libssl3t64`, `CVE-2026-103111` sur `libpcre2-8-0`, `CVE-2026-124851` sur `libzstd1`, `CVE-2026-109518` sur `apt`), décision de **rebuild planifié en TD06** sur une base `python:3.12-slim` patchée et épinglée, avec nouveau scan obligatoire du nouveau digest ; acceptation temporaire documentée jusqu'à l'**échéance `2026-12-15`** (responsable : `antonin.charron`).
  - **Décision pour les 13 CVE `HIGH` sans correctif (`NO_FIX`) :** Acceptation bornée jusqu'au **`2026-12-31`** avec mitigations actives (non atteignables dans cette architecture : `util-linux` bloqué par `cap_drop: ALL` et non-root, `libsqlite3-0` inutilisé car seul PostgreSQL est employé, QUIC/DTLS/systemd/ncurses/perl non exposés).

---

## 3. Contrôles de durcissement appliqués (`compose.yaml` et `nginx/nginx.conf`)
Comparaison entre la définition TD04 (`d06cea538513434220e855c38c77a9bdc5100a2f`) et la définition durcie TD05 :
- **Segmentation réseau :** Remplacement du réseau unique `default` par deux réseaux bridge dédiés :
  - `edge` (`proxy` ↔ `delivery-api` uniquement — `proxy` ne peut plus joindre `postgres`).
  - `data` (`delivery-api` ↔ `postgres`, `internal: true` — aucun routage sortant).
- **Proxy durci (`proxy`) :**
  - Image non-root épinglée par digest : `nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705` (UID `101`, port interne `8080`, publié uniquement sur `127.0.0.1:8080`).
  - `read_only: true`, `tmpfs` `/tmp` borné (`16m,noexec,nosuid`), `cap_drop: [ALL]`, `no-new-privileges:true`, limites `128m` RAM / `0.5` CPU / `50` PIDs, `server_tokens off`, resolver DNS Docker `127.0.0.11` et timeouts bornés.
- **API durcie (`delivery-api`) :**
  - Exécution non-root `10001:10001`, `read_only: true`, `tmpfs` `/tmp` borné (`32m,noexec,nosuid`), `cap_drop: [ALL]`, `no-new-privileges:true`, limites `256m` RAM / `0.5` CPU / `50` PIDs, aucun port hôte (`PortBindings: {}`), secret monté en `:ro` sur `/run/secrets/db_password.txt`.
- **PostgreSQL durci (`postgres`) avec exception documentée :**
  - `read_only: true`, `tmpfs` `/var/run/postgresql` (`16m`) et `/tmp` (`32m`), volume persistant `td03-postgres-data` en écriture uniquement sur `/var/lib/postgresql/data`, `cap_drop: [ALL]` avec exception minimale `cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETGID, SETUID]` requise par le script d'entrypoint officiel pour basculer vers l'utilisateur non-root `postgres` (`UID 70`, confirmé par `evidence/TD05/postgres-process.txt`), `no-new-privileges:true`, limites `512m` RAM / `1.0` CPU / `100` PIDs, aucun port hôte.

---

## 4. Vérifications positives, négatives et absence de fuite de secret
- **Identités et capacités effectives (`evidence/TD05/runtime-controls.txt`, `api-identity.txt`, `proxy-identity.txt`) :**
  - `delivery-api` : `uid=10001(appuser) gid=10001(appgroup)`, `CapEff: 0000000000000000`, `NoNewPrivs: 1`, `ReadonlyRootfs=true`, `secret_readable=true`.
  - `proxy` : `uid=101(nginx) gid=101(nginx)`, `CapEff: 0000000000000000`, `NoNewPrivs: 1`, `ReadonlyRootfs=true`.
  - `postgres` : processus serveur en régime établi exécuté sous UID `70` non-root (`evidence/TD05/postgres-process.txt`).
- **Action interdite prouvée pour la bonne raison (`evidence/TD05/root-write-denied.txt`) :**
  - Commande diagnostique : `docker exec --user 0 <api_id> sh -c 'touch /app/td05-denied'`
  - Sortie observée : `touch: cannot touch '/app/td05-denied': Read-only file system`
  - Code de sortie : **`exit_code=1`** (prouve que c'est bien le montage en lecture seule du système de fichiers racine qui bloque l'écriture, même sous UID `0`, et non une simple permission POSIX).
- **Chemin nominal autorisé maintenu (`evidence/TD05/smoke-hardened.txt`, `allowed-after-denial.txt`, `regression-hardened.txt`, `runtime-contract-check.txt`) :**
  - `bash scripts/smoke.sh` → `PASS: liveness, readiness, and release-identity checks succeeded` (`exit 0`).
  - `bash scripts/regression.sh` → Lecture confirmée de l'item TD03 `{"created_at":"Fri, 02 Oct 2026 11:46:06 GMT","id":34,"name":"api-synthetic-item"}` (`exit 0`).
  - `bash scripts/verify_runtime_contract.sh` → `PASS: runtime security contract verified for proxy, delivery-api, and postgres` (`exit 0`).
- **Absence de divulgation de secret (`evidence/TD05/secret-leak-check.txt`) :**
  - Exécution d'un conteneur Python isolé (`--network none --read-only --user 10001:10001 --cap-drop ALL`) : `PASS: the current password value was not found in local evidence files`.

---

## 5. Rejeu de la définition nominale (TD04) et retour à la pile durcie
- **Rejeu de définition (*Definition Replay*, sans rollback d'image) :**
  - Extraction isolée du commit `known-good-sha` TD04 (`d06cea538513434220e855c38c77a9bdc5100a2f`) via `git worktree add --detach`.
  - Démarrage avec les volumes préservés et validation via `scripts/smoke.sh` : `PASS` (`evidence/TD05/known-good-smoke.txt`).
- **Retour sur la définition durcie TD05 :**
  - Redéploiement depuis `compose.yaml` durci, nettoyage du worktree temporaire.
  - `scripts/smoke.sh` (`evidence/TD05/returned-hardened-smoke.txt`) et `scripts/regression.sh` (`evidence/TD05/returned-hardened-regression.txt`) : **PASS** (donnée `id=34` toujours intacte).

---

## 6. Limites restantes et risques résiduels
1. **Autorité au niveau du démon Docker (*rootful host*) :** Docker Desktop / Docker Engine s'exécute en mode *rootful* dans la VM Linux hôte ; toute personne ou processus disposant d'un accès au démon Docker conserve un pouvoir équivalent à `root` sur l'hôte. Les contrôles TD05 réduisent l'impact d'une compromission *dans* un conteneur, mais ne neutralisent pas une compromission de l'hôte ou du démon.
2. **Vulnérabilités OS héritées de la base Debian figée :** Les 5 CVE `HIGH` corrigibles restent présentes tant que l'image de base n'est pas reconstruite sur un nouveau digest patché (prévu en **TD06**, avec nouveau scan et déploiement par digest).
3. **Absence de chiffrement TLS en façade :** Le proxy sert HTTP en clair car il est strictement confiné à `127.0.0.1:8080` ; une mise en production publique requiert une terminaison TLS 1.3.
