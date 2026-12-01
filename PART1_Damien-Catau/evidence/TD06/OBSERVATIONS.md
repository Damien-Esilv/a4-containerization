# TD06 — Delivery Pipeline, CI/CD, Digest Promotion and Rollback

## Step 1 — Record the known-good release and finish safe runbooks
- Recorded the current healthy release in [`known-good-release.env`](known-good-release.env) (`ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036`).
- Validated the live stack before any change:
  - [`known-good-smoke.txt`](known-good-smoke.txt): `PASS: liveness, readiness, and release-identity checks succeeded`.
  - [`known-good-regression.txt`](known-good-regression.txt): `PASS: regression, isolation, and release-identity checks succeeded`.
  - [`known-good-version.txt`](known-good-version.txt): `/version` returns `200 OK`.
- Completed [`scripts/deploy.sh`](../../scripts/deploy.sh), [`scripts/rollback.sh`](../../scripts/rollback.sh), and [`scripts/regression.sh`](../../scripts/regression.sh).

### How `scripts/deploy.sh` works
1. Saves the previous healthy digest from `release.env` into `evidence/TD06/previous-release.env` (for rollback).
2. Runs `docker pull <image>@sha256:...` **without rebuilding**: Docker downloads layers from GHCR, **locally recomputes the SHA-256 hash**, and verifies it matches the requested `@sha256:...`. Any single-bit mismatch fails immediately.
3. Reads the OCI label `org.opencontainers.image.revision` from the pulled image (`EXPECTED_GIT_SHA`) to verify the exact embedded commit.
4. Updates `release.env` and `.env` with the new digest, then runs `docker compose --env-file release.env -p docker-delivery up -d --no-build --force-recreate --no-deps delivery-api` (Compose starts the verified local image without touching `postgres` or `td03-postgres-data`).
5. Runs `scripts/smoke.sh` (checking `/healthz`, `/readyz`, and that `/version` returns the matching `git_sha`); on failure, `deploy.sh` automatically triggers `scripts/rollback.sh`.

## Step 2 — Make CI validate and publish one candidate
- **What is GHCR (GitHub Container Registry, `ghcr.io`)?**
  - GitHub's container image registry, directly linked to the `Damien-Esilv/a4-containerization` repository.
- **Workflow steps in [`.github/workflows/container-delivery.yml`](../../.github/workflows/container-delivery.yml):**
  1. **`validate` job:** checks out source (`actions/checkout`), installs Python dependencies with `--require-hashes`, runs `pytest`, and lints `Dockerfile` with `hadolint`. If any step fails, CI stops immediately.
  2. **`build-publish` job (on `push` only, with `packages: write`):** logs into `ghcr.io` with `GITHUB_TOKEN`, builds the image injecting `GIT_SHA=${{ github.sha }}` and `SOURCE_URL`, and pushes it to GHCR with the commit tag and an **immutable digest (`@sha256:...`)**.
  3. **Security & SBOM gate:** scans the exact digest with `trivy` (`--severity CRITICAL --exit-code 1`: fails the pipeline if any critical vulnerability exists) and uploads `sbom-cyclonedx.json` as a CI artifact. CI never connects via SSH and never deploys directly.
- **Important subtlety — What if we pull a public third-party image from the Internet (without our CI)?**
  - Running `docker pull python:3.12-slim` (a mutable **tag** without `@sha256:...`) asks the registry which digest the tag currently points to: Docker verifies network transfer integrity, **but not whether the tag was silently modified or replaced** since yesterday.
  - That is why even third-party public images (`python:3.12-slim`, `postgres:16-alpine`, `nginxinc/nginx-unprivileged:1.29-alpine` in `versions.env` and `compose.yaml`) are **pinned by `@sha256:...`**: `docker pull` verifies the SHA-256 locally against that frozen digest, just like our own CI image.
- Pushed to `main` (`62b349b`) to trigger the `Container delivery` workflow.

## Step 3 — Inspect the CI artifact and obtain digest-specific approval
- `Container delivery` workflow passed (`validate`: `pytest` + `hadolint` OK; `build-publish`: image pushed to GHCR, Trivy `CRITICAL` scan clean, `delivery-api-sbom` artifact uploaded).
- Approved digest for commit `cfefc456e5955da51a3df4eeb78a395e22c12170`:
  `ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:d7e99a010c91a398e85c43ea73c16650dc5c7da0ef6543b8ebad99afe6a1b064`

## Step 4 — Deploy that digest and test the live service
- Ran `./scripts/deploy.sh` with this exact digest ([`deploy.txt`](deploy.txt)):
  - Pulled the digest without building on host.
  - Atomically updated `release.env` and `.env`, then recreated only `delivery-api` (`0.5s`–`0.8s`) without touching `postgres` or `proxy`.
  - `scripts/smoke.sh` → `PASS: liveness, readiness, and release-identity checks succeeded`.
  - `GET http://127.0.0.1:8080/version` → `{"application":"delivery-api","environment":"course-lab","git_sha":"cfefc456e5955da51a3df4eeb78a395e22c12170","version":"1.0.0"}` ([`deployed-version.txt`](deployed-version.txt)).

## Step 5 — Inject a safe regression and execute rollback
- Simulated a regression with `EXPECTED_GIT_SHA=0000... ./scripts/regression.sh`: the check failed as expected ([`regression-failure.txt`](regression-failure.txt)).
- Ran [`scripts/rollback.sh`](../../scripts/rollback.sh) ([`rollback.txt`](rollback.txt)): immediately switched `delivery-api` back to the previous digest recorded in `previous-release.env`, with zero data loss in PostgreSQL (`td03-postgres-data`).
- Final re-deployment on the healthy digest `cfefc456...` (`sha256:d7e99a01...`): both `smoke.sh` and `regression.sh` pass (`PASS`).
