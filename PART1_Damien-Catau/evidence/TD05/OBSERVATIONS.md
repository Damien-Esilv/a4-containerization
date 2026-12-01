# TD05 — Container Security, SBOM and Hardening

## Step 1 — Name the threat and exact artifact
- **Exact artifact:** in security, we do not validate a vague mutable tag, but the exact immutable image identified by its SHA-256 cryptographic digest (`ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036` in `release.env`), paired with its `Dockerfile` and `compose.yaml`.
- **Threat Model:** if an attacker exploits a flaw in the Python API or Nginx, they could attempt to:
  1. Modify Python code (`wsgi.py`, `app/`) or drop a malicious file onto the container's disk.
  2. Abuse Linux capabilities or a `setuid` binary to escalate privileges to `root`.
  3. Compromise the entire host machine if the Docker socket (`/var/run/docker.sock`) were mounted inside a container.
- **Static analysis of `Dockerfile` with `hadolint`:** `hadolint` lints the `Dockerfile` line by line before image build to catch bad practices (unpinned versions, uncleaned caches, missing non-root user, etc.). Running it on `Dockerfile` returned zero errors and zero warnings ([`hadolint.txt`](hadolint.txt)).

## Step 2 — Produce an SBOM and scan without a daemon socket
- **SBOM (Software Bill of Materials):** the complete "ingredient list" of the Docker image in standard JSON format (CycloneDX), listing every Debian package and Python library with its exact version. During a global vulnerability event (like Log4j), the SBOM immediately identifies affected images without inspecting live servers.
- **Socket-less `trivy` scan:** `trivy` inspects the exported image archive (`docker save` → `--input /image.tar`) **without ever mounting `/var/run/docker.sock`**, generates the SBOM ([`sbom-cyclonedx.json`](sbom-cyclonedx.json), `205K`), and checks packages against known CVEs ([`trivy-vulns.txt`](trivy-vulns.txt), `79K`).
- **Scan results:** `0` vulnerabilities across all Python packages (`flask`, `gunicorn`, `psycopg`, `werkzeug`, `jinja2`, `pip`, etc.); `61` `HIGH` and `0` `CRITICAL` vulnerabilities in the `debian 13.7` base OS packages.

## Step 3 — Build your hardening and test the permitted path
- **Hardening applied in [`compose.yaml`](../../compose.yaml)** on `delivery-api` and `proxy` (*least-privilege* baseline hygiene, independent of the Trivy scan):
  - `read_only: true`: container root filesystem mounted read-only.
  - `tmpfs` with `noexec,nosuid` on `/tmp` (and `/var/cache/nginx` with `uid=101,gid=101,mode=0755` so `nginx-unprivileged` can create `client_temp` directories without making the rest of the filesystem writable).
  - `cap_drop: ["ALL"]`: drops all Linux kernel capabilities.
  - `security_opt: ["no-new-privileges:true"]`: blocks privilege escalation (`setuid`, `sudo`).
- **Permitted path verification:** all three services are `Up (healthy)` ([`hardened-ps.txt`](hardened-ps.txt)), and `GET /healthz`, `GET /readyz`, `GET /api/items` on `127.0.0.1:8080` all return `200 OK` ([`permitted-healthz.txt`](permitted-healthz.txt), [`permitted-readyz.txt`](permitted-readyz.txt), [`permitted-items.txt`](permitted-items.txt)).

## Step 4 — Prove a forbidden action fails for the intended reason
- Intentional write test inside the hardened containers:
  - `docker exec docker-delivery-delivery-api-1 touch /app/hack.txt` → `touch: cannot touch '/app/hack.txt': Read-only file system` ([`forbidden-write-api.txt`](forbidden-write-api.txt)).
  - `docker exec docker-delivery-proxy-1 touch /etc/hack.txt` → `touch: /etc/hack.txt: Read-only file system` ([`forbidden-write-proxy.txt`](forbidden-write-proxy.txt)).
- Filesystem tampering attempts therefore fail for the exact intended reason (`Read-only file system`).

## Step 5 — Triage, verify recovery and save
- **Triage of the 61 `HIGH` CVEs (`0` `CRITICAL`):**
  - **Python application dependencies:** `0` CVEs — no action needed on `requirements.txt`.
  - **Debian OS packages (`debian 13.7`):**
    - Packages marked `fixed` (`apt`, `libpcre2-8-0`, `libzstd1`, `zlib1g`, `openssl` DTLS): come from the course-pinned `python:3.12-slim` base image (`versions.env`). To be updated on the next instructor-approved base image refresh.
    - Packages marked `affected` or `fix_deferred` (`util-linux`/`bsdutils`/`mount`/`login`, `libsqlite3-0`, `libsystemd0`, `ncurses`, `libacl1`, `perl-base`): no Debian patch available yet; furthermore, our API does not use `mount`, `systemd`, or `sqlite` (it uses PostgreSQL), and impact is strongly mitigated by non-root execution (`UID 10001`), `read_only: true`, `cap_drop: ALL`, and `no-new-privileges:true`.
- **Verified recovery:** the entire stack restarts cleanly and stays operational with hardening controls active.
