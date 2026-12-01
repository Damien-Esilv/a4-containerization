# TD02 — Reproducible Image Engineering

## Step 1 — Complete the image definition · 30 minutes

This step focused on creating a production-grade `Dockerfile` meeting strict security, traceability, and reproducibility requirements:

- **Multi-Stage Build**: Clean separation between the build environment (`builder`) and the minimal production environment (`runtime`) to keep the final image slim.
- **Supply-Chain Security**: Base image pinned by its cryptographic SHA-256 digest (`python:3.12-slim@sha256:44ff437...`) and Python packages installed with strict hash verification (`--require-hashes`).
- **Principle of Least Privilege**: Creation and selection of a dedicated non-privileged user (`UID/GID 10001`) to run the application safely.
- **OCI Standards & Supervision**:
  - Normalized OCI metadata labels (version, Git commit, source URL).
  - Bounded liveness `HEALTHCHECK` on `/healthz`.
  - Gunicorn started in exec-form (PID 1) to ensure clean `SIGTERM` signal handling.
- **Evidence Collection**: Built the image with dynamic Git commit injection and captured output in `evidence/TD02/docker-build.txt`.

---

## Step 2 — Build twice and inspect source identity · 35 minutes

- **Git Initialization & Versioning**:
  - Initialized the local Git repository, committed the starter project, and linked it to the remote GitHub repository (`a4-containerization`).
  - Full Git commit SHA tracking embedded into OCI labels.
- **Layer Cache Analysis**:
  - Executed two consecutive builds (`build-first.txt` and `build-second.txt`).
  - The second build demonstrated Docker layer caching with dependency layers marked `CACHED`, proving proper instruction ordering (`requirements.txt` copied and installed before application source).
- **Metadata Inspection**:
  - Verified via `docker image inspect` (`image-inspect.txt`) that `User: 10001:10001` and OCI labels (`version: 0.2.0`, `revision: 9d0ada777a95a79afd1c82a4bb16410d37b943be`, `source`) are properly embedded in the final image.

---

## Step 3 — Run the candidate and test its HTTP contract · 30 minutes

The goal of this step was to run the `td02-api` container (`scripts/td02-api.sh`) and verify its HTTP endpoints on host port `127.0.0.1:8080` mapped to container port `8000`.

### Issues Encountered & Fixes

1. **Platform/image mismatch on Apple Silicon**: `--platform linux/amd64` forced a remote pull instead of using the locally built image.
   - **Fix**: Removed `--platform` for native Apple Silicon (`arm64`) execution.
2. **`PermissionError: [Errno 13]`**: Non-privileged user `10001` lacked read permissions on `/app/wsgi.py`.
   - **Fix**: Added `--chown=10001:10001` when copying files in the `Dockerfile`.
3. **`ModuleNotFoundError: No module named 'app'`**: The application package was not copied into the `runtime` stage.
   - **Fix**: Added `COPY --chown=10001:10001 app/ ./app/` in the `Dockerfile`.

### `curl` Verification Results

- `GET /healthz` → **200 OK** (`{"application":"delivery-api","status":"ok"}`): liveness probe works.
- `GET /version` → **200 OK**: returns the image version metadata.
- `GET /readyz` → Non-2xx failure: expected behavior without a running PostgreSQL database at this stage.

### Registry Publication (GHCR)

- Pushed and pulled by immutable digest (`push.txt`, `pull-digest.txt`):
  `ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036`
