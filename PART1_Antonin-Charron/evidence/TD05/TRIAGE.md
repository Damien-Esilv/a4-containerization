# TD05 — Triage des vulnérabilités et décisions de risque (*Vulnerability Triage*)

## 1. Contexte de l'analyse
- **Image scannée (digest immuable) :** `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`
- **Scanner épinglé :** `aquasec/trivy:0.73.0@sha256:4bbf3824d974b27631005e2e6194d4d8fbd6e72c4a9e04cf521e25c5cb07f` (mode hors-socket sur archive `.tar` montée en `:ro`).
- **Date UTC du scan :** `2026-12-01T10:32:39Z` (base Debian `13.7`, 87 paquets OS + 13 paquets PyPI, 101 composants au total dans `evidence/TD05/sbom.cdx.json` au format CycloneDX 1.7).
- **Empreintes d'intégrité (`evidence/TD05/scanner-artifacts.sha256`) :**
  - `sbom.cdx.json` : `8d320cbfacde9651a781c91380f6ab2c49b4dcff66234c641e848c9609378851`
  - `vulnerabilities.json` : `1fd70787a3c99a724062bd7e0fba15096d700b79a911288adf7c2ee36dad1a1e`
- **Synthèse quantitative observée (scan non filtré) :**
  - `CRITICAL` : **0**
  - `HIGH` : **61** occurrences (correspondant à **18 CVE uniques**, toutes dans les paquets système Debian de la base `python:3.12-slim` ; **0** CVE `HIGH`/`CRITICAL` dans les 13 dépendances Python `Flask`, `Werkzeug`, `gunicorn`, `psycopg`, `Jinja2`, etc.).
  - `MEDIUM` : **143**
  - `LOW` : **94**
  - `UNKNOWN` : **14**

---

## 2. Triage détaillé des 18 CVE `HIGH` observées

### A. Vulnérabilités `HIGH` disposant d'un correctif Debian (5 CVE uniques → **Rebuild planifié**)

| CVE | Composant(s) & version installée | Version corrigée | Atteignabilité dans `delivery-api` | Chemin d'attaque | Décision (*Disposition*) | Responsable | Date de revue / échéance | Risque résiduel |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **CVE-2026-85091** | `zlib1g` (`1:1.3.dfsg+really1.3.1-1+b1`) | `1:1.3.dfsg+really1.3.1-1+deb13u1` | **Faible / indirecte** : `zlib` est lié au runtime Python, mais l'API ne décompresse aucun flux gzip fourni par l'utilisateur (`MAX_CONTENT_LENGTH=16KB`, JSON brut uniquement). | Débordement tas dans `gz_vacate()` si des données compressées contrôlées étaient traitées par zlib. | **Rebuild (TD06)** sur une image de base `python:3.12-slim` épinglée et mise à jour, puis nouveau scan du nouveau digest avant promotion. | Propriétaire projet (`antonin.charron`) | `2026-12-15` | Faible en attendant le rebuild : pas de décompression utilisateur sur le chemin HTTP ; conteneur non-root, `read_only`, `cap_drop: ALL`. |
| **CVE-2026-84782** | `libssl3t64`, `openssl`, `openssl-provider-legacy` (`3.5.7-1~deb13u2`) | `3.5.7-1~deb13u3` | **Non atteignable** : concerne la retransmission de handshake **DTLS** (UDP). L'API expose uniquement HTTP sur TCP `8000` derrière Nginx sur un réseau privé `edge`. | Fuite mémoire via handshake DTLS malformé. | **Rebuild (TD06)** avec la nouvelle base Debian corrigée ; acceptation temporaire d'ici la release TD06. | Propriétaire projet (`antonin.charron`) | `2026-12-15` | Nul sur le chemin nominal (aucun socket UDP/DTLS ouvert). |
| **CVE-2026-103111** | `libpcre2-8-0` (`10.46-1~deb13u2`) | `10.46-1~deb13u3` | **Non atteignable** : Python utilise son moteur regex intégré (`re`), pas `libpcre2`, et aucun motif regex n'est fourni par l'utilisateur. | Écriture hors limites via expression régulière PCRE2 forgée. | **Rebuild (TD06)** avec la base corrigée. | Propriétaire projet (`antonin.charron`) | `2026-12-15` | Nul sur les routes API existantes. |
| **CVE-2026-124851** | `libzstd1` (`1.5.7+dfsg-1`) | `1.5.7+dfsg-1+deb13u1` | **Non atteignable** : aucune compression/décompression Zstandard utilisée par Flask, Gunicorn ou `psycopg`. | Divulgation de tampon non initialisé lors d'opérations zstd. | **Rebuild (TD06)** avec la base corrigée. | Propriétaire projet (`antonin.charron`) | `2026-12-15` | Nul dans le profil fonctionnel actuel. |
| **CVE-2026-109518** | `apt`, `libapt-pkg7.0` (`3.0.3`) | `3.0.4` | **Non atteignable au runtime** : `apt` n'est jamais invoqué dans le conteneur d'exécution (`USER 10001`, `read_only: true`, aucune écriture système). | Exécution de code via réutilisation de lien dur lors de téléchargements `apt`. | **Rebuild (TD06)** sur base mise à jour (et à terme migration vers une base distroless sans gestionnaire de paquets). | Propriétaire projet (`antonin.charron`) | `2026-12-15` | Nul au runtime (`read_only` + non-root empêchent toute exécution d'`apt`). |

> **Décision directrice pour les 5 CVE corrigibles :** Comme le TD05 impose de conserver le digest exact du TD02 pour le durcissement runtime, ces 5 CVE font l'objet d'une **acceptation bornée jusqu'au `2026-12-15`** puis d'un **rebuild obligatoire en TD06** sur une base `python:3.12-slim` patchée et épinglée, suivi d'un nouveau scan Trivy du **nouveau digest** avant toute promotion.

---

### B. Vulnérabilités `HIGH` sans correctif amont disponible (`NO_FIX`, 13 CVE uniques → **Mitigation + Acceptation bornée**)

| Groupe / CVE | Composant(s) & version | Correctif | Atteignabilité dans `delivery-api` | Chemin d'attaque | Décision (*Disposition*) | Responsable | Date de revue | Risque résiduel & mitigations actives |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **CVE-2026-76642, CVE-2026-78408, CVE-2026-78409, CVE-2026-78410** (4 CVE) | `util-linux`, `mount`, `login`, `bsdutils`, `libblkid1`, `libmount1`, `libsmartcols1`, `libuuid1`, `liblastlog2-2` (`2.41.5-0+deb13u1`) | Aucun (`NO_FIX`) | **Non atteignable** : concernent `mount`, `nsenter --join-cgroup` et les hooks privilégiés de montage. | Escalade de privilèges locale nécessitant `CAP_SYS_ADMIN` ou un accès shell privilégié. | **Mitigate + Time-bounded accept** (exception documentée). | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Très faible : `cap_drop: [ALL]` (`CapEff=0`), `no-new-privileges:true`, UID `10001`, `read_only: true` bloquent tout `mount`/`nsenter`. |
| **CVE-2026-119373, CVE-2026-119374, CVE-2026-119379** (3 CVE) | `libsqlite3-0` (`3.46.1-7+deb13u2`) | Aucun (`NO_FIX`) | **Non atteignable** : l'application utilise exclusivement **PostgreSQL** (`psycopg 3.2.9`), jamais SQLite, FTS5 ni les changesets SQLite. | Corruption mémoire via index FTS5 ou session changeset SQLite forgé. | **Time-bounded accept** jusqu'à publication du correctif Debian. | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Nul tant que SQLite n'est pas importé ou alimenté par des entrées externes. |
| **CVE-2026-107494, CVE-2026-124709** (2 CVE) | `libssl3t64`, `openssl`, `openssl-provider-legacy` (`3.5.7-1~deb13u2`) | Aucun (`NO_FIX`) | **Non atteignable** : concernent le traitement de trames/flux **QUIC** (UDP/HTTP3). L'API sert uniquement HTTP/1.1 TCP derrière Nginx. | DoS mémoire via trames QUIC non bornées. | **Time-bounded accept** + surveillance advisories Debian. | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Nul sur HTTP/1.1 TCP ; mémoire conteneur bornée à `256 MiB` (`mem_limit`). |
| **CVE-2026-16742** | `libsystemd0`, `libudev1` (`257.13-1~deb13u1`) | Aucun (`NO_FIX`) | **Non atteignable** : concerne `systemd-homed`, service absent du conteneur (PID 1 est `gunicorn`). | Escalade locale via enregistrement `systemd-homed` non signé. | **Time-bounded accept**. | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Nul (`systemd` non exécuté dans le conteneur). |
| **CVE-2026-54369** | `libacl1` (`2.3.2-2+b1`) | Aucun (`NO_FIX`) | **Non atteignable** : l'API n'effectue aucune gestion d'ACL POSIX sur le système de fichiers. | Traversée de lien symbolique via fonctions `libacl`. | **Mitigate + Time-bounded accept**. | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Nul (`read_only: true` + non-root `10001` + `cap_drop: ALL`). |
| **CVE-2025-69720** | `libncursesw6`, `libtinfo6`, `ncurses-base`, `ncurses-bin` (`6.5+20250216-2`) | Aucun (`NO_FIX`) | **Non atteignable** : bibliothèque d'interface terminal jamais utilisée par le serveur WSGI Flask/Gunicorn. | Débordement tampon via entrée terminfo malveillante. | **Time-bounded accept**. | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Nul sur le chemin réseau HTTP. |
| **CVE-2026-9538** | `perl-base` (`5.40.1-6+deb13u1`) | Aucun (`NO_FIX`) | **Non atteignable** : Perl (`Archive::Tar`) n'est pas appelé par l'application Python. | DoS via en-tête tar forgé traité par `perl-Archive-Tar`. | **Time-bounded accept**. | Propriétaire projet (`antonin.charron`) | `2026-12-31` | Nul dans le runtime Flask/Gunicorn. |

---

## 3. Remarque sur les dépendances applicatives Python (SBOM)
L'inventaire CycloneDX (`evidence/TD05/sbom.cdx.json`) recense **13 paquets PyPI** (`Flask 3.1.2`, `Werkzeug 3.1.8`, `gunicorn 23.0.0`, `psycopg 3.2.9`, `psycopg-binary 3.2.9`, `Jinja2 3.1.6`, `MarkupSafe 3.0.3`, `blinker 1.9.0`, `click 8.4.2`, `itsdangerous 2.2.0`, `packaging 26.3`, `pip 25.0.1`, `typing_extensions 4.16.0`), tous installés avec `--require-hashes` au TD02. **Aucune vulnérabilité `CRITICAL` ou `HIGH`** n'a été détectée sur la couche applicative Python dans ce scan.

## 4. Condition de réévaluation
Toute modification de l'image de base (`Dockerfile`), des dépendances (`requirements.txt`), ou tout passage au-delà de la date d'échéance (`2026-12-15` pour les CVE corrigibles, `2026-12-31` pour les exceptions sans correctif) **invalide** ces décisions et impose un nouveau scan Trivy lié au nouveau digest SHA-256.
