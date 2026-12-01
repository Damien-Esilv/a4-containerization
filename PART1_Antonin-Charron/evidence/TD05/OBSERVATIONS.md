# TD05 - Container hardening, SBOM, and vulnerability scan

## 1. Image under review & baseline

Captured at `2026-12-01T10:31:42Z` (`image-under-review.txt`) on Docker Desktop `4.92.0` / Engine `29.8.0` (`linux/amd64`, rootful daemon in WSL2).

Scanned and running digest:
`ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`

Verified that `release.env`, `scanned-digest.txt`, and the running `delivery-api` container's `.Config.Image` all match. Before applying any hardening, `scripts/smoke.sh` and `scripts/regression.sh` (`id=34`, `api-synthetic-item`) both passed (`before-smoke.txt`, `before-regression.txt`).

## 2. Threat model, SBOM, and Trivy scan (no Docker socket)

Wrote the threat model in `evidence/TD05/THREAT_MODEL.md` covering 6 assets: Docker daemon socket, DB network, secret file, API/proxy filesystems, image identity, and runtime dependencies.

To avoid mounting `/var/run/docker.sock`, I exported the image with `docker image save` into a temp directory and mounted that `.tar` read-only into pinned Trivy (`aquasec/trivy:0.73.0@sha256:4bbf3824d974b70f27631005e2e6194d4d8fbd6e72c4a9e04cf521e25c5cb07f`). Trivy downloaded `trivy-db:2` (`139.81 MiB` at `2026-12-01T10:32:39Z`, `trivy-stderr.txt`) and scanned `debian 13.7` (87 OS packages) + 13 PyPI packages.

Checksum verification (`sha256sum --check evidence/TD05/scanner-artifacts.sha256`) passed:
- `sbom.cdx.json` (CycloneDX `1.7`, `101` components): `8d320cbfacde9651a781c91380f6ab2c49b4dcff66234c641e848c9609378851`
- `vulnerabilities.json`: `1fd70787a3c99a724062bd7e0fba15096d700b79a911288adf7c2ee36dad1a1e`

Scan counts: **`0 CRITICAL`**, `61 HIGH` (18 unique CVEs, all in Debian OS packages — **`0` in PyPI packages**), `143 MEDIUM`, `94 LOW`, `14 UNKNOWN`. Full triage is in `evidence/TD05/TRIAGE.md`. In short: 5 `HIGH` CVEs have Debian fixes (`zlib1g`, `openssl`, `libpcre2-8-0`, `libzstd1`, `apt`) and are scheduled for a base-image rebuild in TD06 (accepted until `2026-12-15`); the other 13 have no upstream fix (`NO_FIX`) and aren't reachable in our setup anyway (accepted until `2026-12-31`).

## 3. Hardening applied (`compose.yaml` & `nginx.conf`)

Compared to TD04 (`d06cea538513434220e855c38c77a9bdc5100a2f`):
- **Network split**: replaced the single `default` network with `edge` (`proxy` <-> `delivery-api`) and `data` (`delivery-api` <-> `postgres`, `internal: true`). `proxy` can no longer reach `postgres` at all.
- **`proxy`**: pinned `nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705` (UID `101`), `127.0.0.1:8080` only, `read_only: true`, `/tmp` `tmpfs` (`16m,noexec,nosuid`), `cap_drop: [ALL]`, `no-new-privileges:true`, `128m` / `0.5` CPU / `50` PIDs, `server_tokens off`, and `resolver 127.0.0.11` in `nginx.conf`.
- **`delivery-api`**: `10001:10001`, `read_only: true`, `/tmp` `tmpfs` (`32m,noexec,nosuid`), `cap_drop: [ALL]`, `no-new-privileges:true`, `256m` / `0.5` CPU / `50` PIDs, no host ports, secret mounted `:ro`.
- **`postgres`**: `read_only: true` with `tmpfs` on `/var/run/postgresql` (`16m`) and `/tmp` (`32m`), `td03-postgres-data` on `/var/lib/postgresql/data`, `cap_drop: [ALL]` with the minimal entrypoint exception `cap_add: [CHOWN, DAC_OVERRIDE, FOWNER, SETGID, SETUID]` so `docker-entrypoint.sh` can drop to `postgres` UID `70` (`postgres-process.txt`), `no-new-privileges:true`, `512m` / `1.0` CPU / `100` PIDs.

## 4. Verification: permitted, denied, and secret check

- **Identities & controls** (`runtime-controls.txt`, `api-identity.txt`, `proxy-identity.txt`): `delivery-api` runs as `10001:10001` with `CapEff: 0000000000000000`, `NoNewPrivs: 1`, `ReadonlyRootfs=true`; `proxy` runs as `101(nginx)` with the same restrictions; `postgres` runs steady-state as UID `70`.
- **Negative test (`root-write-denied.txt`)**: ran `docker exec --user 0 <api_id> sh -c 'touch /app/td05-denied'` -> failed with `touch: cannot touch '/app/td05-denied': Read-only file system` (`exit_code=1`). Even overriding to UID `0` cannot write to `/app` because the root filesystem itself is read-only.
- **Positive tests**: `smoke.sh`, `regression.sh` (`id=34` intact), and `verify_runtime_contract.sh` all passed (`smoke-hardened.txt`, `allowed-after-denial.txt`, `regression-hardened.txt`, `runtime-contract-check.txt`).
- **Secret leak check (`secret-leak-check.txt`)**: an isolated Python container (`--network none --read-only --user 10001:10001 --cap-drop ALL`) confirmed the current DB password does not appear in any local evidence file.

## 5. TD04 replay and return to hardened stack

Checked out TD04 `known-good-sha` (`d06cea538513434220e855c38c77a9bdc5100a2f`) in a detached `git worktree`, started it with preserved volumes (`known-good-smoke.txt`: `PASS`), then cleaned up the worktree and switched back to the hardened TD05 `compose.yaml`. Both `smoke.sh` and `regression.sh` still pass (`returned-hardened-smoke.txt`, `returned-hardened-regression.txt`).

## 6. Remaining limits

1. Docker Desktop runs a rootful daemon in the WSL2 VM, so anyone with access to the Docker socket still effectively has root on that VM. Container hardening limits the blast radius of an app compromise, not a host/daemon compromise.
2. The 5 fixable Debian `HIGH` CVEs remain until we rebuild on a newer `python:3.12-slim` digest in TD06.
3. No TLS on `proxy` yet — acceptable while bound strictly to `127.0.0.1:8080`, not for public exposure.
