# TD05 - Threat Model

## 1. Host context & trust boundaries

- **Runtime**: Docker Desktop `4.92.0` (Engine `29.8.0`, API `1.56`, `linux/amd64`) with WSL2 Ubuntu, rootful daemon.
- **Image under review**: `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03` (`version: 0.2.0`, `git_sha: 2e1153808bc4cbf5f92e89ed547cb45092e54f29`).
- **Trust boundaries**:
  1. Host <-> `proxy`: only loopback `127.0.0.1:8080` -> `proxy:8080` is exposed.
  2. `edge` network (`proxy` <-> `delivery-api:8000`): proxy cannot reach `postgres`.
  3. `data` network (`delivery-api` <-> `postgres:5432`, `internal: true`): no outbound routing.
  4. Volumes (`td03-postgres-data`, `td03-postgres-secret`): DB files and `:ro` password file kept separate.

## 2. Abuse cases & controls

| # | Asset | Attack path | Control | Falsification test |
| :--- | :--- | :--- | :--- | :--- |
| 1 | Docker daemon (`/var/run/docker.sock`) | Compromised container or scanner accesses mounted socket to launch a privileged container and take over the host | Never mount `docker.sock`, no `privileged`, no host namespaces; Trivy scans a `:ro` `.tar` export | `docker inspect` confirms no `docker.sock` in `.Mounts` and `Privileged=false`; `verify_runtime_contract.sh` fails if found |
| 2 | Database (`postgres:5432`) | Local attacker or compromised proxy connects directly to PostgreSQL | No host ports (`PortBindings: {}`), `postgres` only on `data` (`internal: true`), `proxy` only on `edge` | `docker inspect` shows `PortBindings == {}`; `proxy` cannot resolve `postgres` or connect to `5432` |
| 3 | Secret (`db_password.txt`) | Reading `docker inspect`, image layers, `.env`, or evidence files | Stored in `td03-postgres-secret` (`:ro` at `/run/secrets/db_password.txt`, `0440` group `10001`), passed via `POSTGRES_PASSWORD_FILE` only | Isolated Python check (`--network none`) confirms password is absent from `evidence/`; `scan_submission.sh` + no `POSTGRES_PASSWORD` in `.Config.Env` |
| 4 | API & Proxy filesystems (`/app`, `/etc/nginx`) | RCE or path traversal drops a webshell or edits Nginx config | `read_only: true`, non-root (`10001:10001` / `101`), `cap_drop: [ALL]`, `no-new-privileges:true`, `tmpfs` (`noexec,nosuid`) on `/tmp` | `docker exec --user 0 <api_id> touch /app/td05-denied` must fail with `Read-only file system` while `smoke.sh` still passes |
| 5 | Image identity | Swapping a mutable tag (`:latest`, `:0.2.0`) for an unaudited image | Pinned by `@sha256:551f77f...` in `release.env` and `compose.yaml`; SBOM and Trivy tied to that digest | `.Config.Image` of running `delivery-api` matches `scanned-digest.txt` and `release.env` |
| 6 | Runtime deps (Flask, Gunicorn, Debian libs) | Exploiting a known CVE in Python or OS packages over HTTP | `--require-hashes` in `requirements.txt`, digest-pinned base image, CycloneDX SBOM + Trivy scan, `mem_limit`/`cpus`/`pids_limit` | `sha256sum --check scanner-artifacts.sha256` passes; valid CycloneDX JSON; all `HIGH`/`CRITICAL` CVEs triaged in `TRIAGE.md` |

## 3. Tradeoffs & residual risks

1. **PostgreSQL entrypoint exception**: unlike `delivery-api` and `proxy`, `postgres` needs to write to `/var/lib/postgresql/data` and `/var/run/postgresql`, and `postgres:16-alpine`'s entrypoint briefly starts as root to fix ownership before dropping to `postgres` (UID `70`). So `postgres` keeps `read_only: true` + `tmpfs` on `/var/run/postgresql` and `/tmp`, `cap_drop: [ALL]`, and only `CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETGID`, `SETUID` added back.
2. **Rootful Docker daemon**: on Docker Desktop / WSL2, access to the Docker daemon is still equivalent to root on the VM. Hardening limits container blast radius, not host compromise.
3. **No TLS locally**: HTTP is plain text because `proxy` only binds `127.0.0.1:8080`. Any public deployment would need TLS termination in front.
