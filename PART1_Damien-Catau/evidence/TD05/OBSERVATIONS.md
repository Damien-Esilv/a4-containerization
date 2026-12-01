# TD05 - Container Security, SBOM and Hardening

## Step 1 - Name the threat and exact artifact
- Exact artifact: in security we do not validate a mutable tag, we validate the exact immutable image by its SHA-256 digest (`ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036` in `release.env`), with its `Dockerfile` and `compose.yaml`.
- Threat model: if an attacker finds a flaw in the Python API or Nginx, they could try to:
  1. Modify the Python code (`wsgi.py`, `app/`) or write a malicious file on the container disk.
  2. Use Linux capabilities or a `setuid` binary to get `root` privileges.
  3. Take control of the host machine if `/var/run/docker.sock` were mounted in a container.
- Static check of `Dockerfile` with `hadolint`: `hadolint` checks the `Dockerfile` line by line before building to catch bad practices (unpinned versions, uncleaned caches, root user, etc.). Running it on `Dockerfile` gave no errors or warnings (`hadolint.txt`).

## Step 2 - Produce an SBOM and scan without a daemon socket
- SBOM (Software Bill of Materials): a full list of everything inside the Docker image in CycloneDX JSON format, showing every Debian package and Python library with its exact version. If a major flaw happens (like Log4j), the SBOM helps find which images are affected without inspecting live servers.
- Scan with `trivy` without Docker socket: `trivy` scans the exported image archive (`docker save` -> `--input /image.tar`) without ever mounting `/var/run/docker.sock`, generates `sbom-cyclonedx.json` (`205K`), and compares packages against known CVEs (`trivy-vulns.txt`, `79K`).
- Scan results: `0` vulnerabilities in all Python packages (`flask`, `gunicorn`, `psycopg`, `werkzeug`, `jinja2`, `pip`, etc.); `61` `HIGH` and `0` `CRITICAL` vulnerabilities in the `debian 13.7` base OS packages.

## Step 3 - Build your hardening and test the permitted path
- Hardening added in `compose.yaml` on `delivery-api` and `proxy` (least privilege hygiene, separate from the Trivy scan):
  - `read_only: true`: the container root filesystem is mounted read-only.
  - `tmpfs` with `noexec,nosuid` on `/tmp` (and `/var/cache/nginx` with `uid=101,gid=101,mode=0755` so `nginx-unprivileged` can create temp folders like `client_temp` without making the rest of the disk writable).
  - `cap_drop: ["ALL"]`: removes all Linux kernel capabilities.
  - `security_opt: ["no-new-privileges:true"]`: blocks privilege escalation (`setuid`, `sudo`).
- Permitted path check: all 3 services are `Up (healthy)` (`hardened-ps.txt`), and `GET /healthz`, `GET /readyz`, `GET /api/items` on `127.0.0.1:8080` all return `200 OK` (`permitted-healthz.txt`, `permitted-readyz.txt`, `permitted-items.txt`).

## Step 4 - Prove a forbidden action fails for the intended reason
- Write test inside the hardened containers:
  - `docker exec docker-delivery-delivery-api-1 touch /app/hack.txt` -> `touch: cannot touch '/app/hack.txt': Read-only file system` (`forbidden-write-api.txt`).
  - `docker exec docker-delivery-proxy-1 touch /etc/hack.txt` -> `touch: /etc/hack.txt: Read-only file system` (`forbidden-write-proxy.txt`).
- File modification attempts fail for the exact expected reason (`Read-only file system`).

## Step 5 - Triage, verify recovery and save
- Triage of the 61 `HIGH` CVEs (`0` `CRITICAL`):
  - Python dependencies: `0` CVEs, nothing to change in `requirements.txt`.
  - Debian OS packages (`debian 13.7`):
    - Packages marked `fixed` (`apt`, `libpcre2-8-0`, `libzstd1`, `zlib1g`, `openssl` DTLS): come from the frozen `python:3.12-slim` base image (`versions.env`). To be updated on the next approved base image refresh.
    - Packages marked `affected` or `fix_deferred` (`util-linux`/`bsdutils`/`mount`/`login`, `libsqlite3-0`, `libsystemd0`, `ncurses`, `libacl1`, `perl-base`): no Debian fix available yet. Also our API does not use `mount`, `systemd`, or `sqlite` (it uses PostgreSQL), and risk is reduced by non-root `UID 10001`, `read_only: true`, `cap_drop: ALL`, and `no-new-privileges:true`.
- Recovery check: the whole stack restarts cleanly and stays working with hardening active.
