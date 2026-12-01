# TD06 - Delivery Pipeline, CI/CD, Digest Promotion and Rollback

## Step 1 - Record the known-good release and finish safe runbooks
- Saved the current healthy version in `known-good-release.env` (`ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:bed4135f9fde5368dcb1475bfb488f0edabeebeb0328b6eead7b898459706036`).
- Tested the live stack before making changes:
  - `known-good-smoke.txt`: `PASS: liveness, readiness, and release-identity checks succeeded`.
  - `known-good-regression.txt`: `PASS: regression, isolation, and release-identity checks succeeded`.
  - `known-good-version.txt`: `/version` returns `200 OK`.
- Finished `scripts/deploy.sh`, `scripts/rollback.sh`, and `scripts/regression.sh`.

How `scripts/deploy.sh` works:
1. Saves the old healthy digest from `release.env` into `evidence/TD06/previous-release.env` (for rollback).
2. Runs `docker pull <image>@sha256:...` without rebuilding: Docker pulls layers from GHCR, recalculates the SHA-256 locally, and checks it matches the requested `@sha256:...`. If one bit differs, the pull fails.
3. Reads the OCI label `org.opencontainers.image.revision` from the pulled image (`EXPECTED_GIT_SHA`) to get the exact commit inside.
4. Updates `release.env` and `.env` with the new digest, then runs `docker compose --env-file release.env -p docker-delivery up -d --no-build --force-recreate --no-deps delivery-api` (Compose starts the verified local image without touching `postgres` or `td03-postgres-data`).
5. Runs `scripts/smoke.sh` (checks `/healthz`, `/readyz`, and that `/version` returns the matching `git_sha`); if it fails, `deploy.sh` automatically runs `scripts/rollback.sh`.

## Step 2 - Make CI validate and publish one candidate
- What is GHCR (GitHub Container Registry, `ghcr.io`)?
  - It is GitHub's registry for storing Docker images, directly linked to `Damien-Esilv/a4-containerization`.
- Steps in `.github/workflows/container-delivery.yml`:
  1. `validate` job: checks out code (`actions/checkout`), installs Python deps with `--require-hashes`, runs `pytest`, and lints `Dockerfile` with `hadolint`. If any step fails, CI stops right away.
  2. `build-publish` job (only on `push`, with `packages: write`): logs into `ghcr.io` with `GITHUB_TOKEN`, builds the image with `GIT_SHA=${{ github.sha }}` and `SOURCE_URL`, and pushes to GHCR with the commit tag and an immutable `@sha256:...` digest.
  3. Security and SBOM check: scans the exact digest with `trivy` (`--severity CRITICAL --exit-code 1` to block if a critical flaw appears) and uploads `sbom-cyclonedx.json` as a CI artifact. CI never connects via SSH and never deploys itself.
- Important detail - What if we pull a public image from the Internet without our CI?
  - If we just run `docker pull python:3.12-slim` (a mutable tag without `@sha256:...`), Docker asks the registry what digest the tag points to at that moment: it checks network integrity, but not whether the tag was changed or replaced since yesterday.
  - That is why even for third-party public images (`python:3.12-slim`, `postgres:16-alpine`, `nginxinc/nginx-unprivileged:1.29-alpine` in `versions.env` and `compose.yaml`), we pin the official `@sha256:...` digest: `docker pull` verifies the SHA-256 locally against that fixed digest, just like our CI image.
- Pushed to `main` (`62b349b`) to trigger the `Container delivery` workflow.

## Step 3 - Inspect the CI artifact and obtain digest-specific approval
- `Container delivery` workflow passed (`validate`: `pytest` + `hadolint` OK; `build-publish`: image pushed to GHCR, Trivy `CRITICAL` scan clean, `delivery-api-sbom` artifact generated).
- Approved digest for commit `cfefc456e5955da51a3df4eeb78a395e22c12170`:
  `ghcr.io/damien-esilv/a4-containerization/delivery-api@sha256:d7e99a010c91a398e85c43ea73c16650dc5c7da0ef6543b8ebad99afe6a1b064`

## Step 4 - Deploy that digest and test the live service
- Ran `./scripts/deploy.sh` with this exact digest (`deploy.txt`):
  - Pulled the digest without building locally.
  - Updated `release.env` and `.env`, then restarted only `delivery-api` (`0.5s`-`0.8s`) without touching `postgres` or `proxy`.
  - `scripts/smoke.sh` -> `PASS: liveness, readiness, and release-identity checks succeeded`.
  - `GET http://127.0.0.1:8080/version` -> `{"application":"delivery-api","environment":"course-lab","git_sha":"cfefc456e5955da51a3df4eeb78a395e22c12170","version":"1.0.0"}` (`deployed-version.txt`).

## Step 5 - Inject a safe regression and execute rollback
- Simulated a regression with `EXPECTED_GIT_SHA=0000... ./scripts/regression.sh`: the check failed as expected (`regression-failure.txt`).
- Ran `scripts/rollback.sh` (`rollback.txt`): immediately switched `delivery-api` back to the previous digest in `previous-release.env`, with no data loss in PostgreSQL (`td03-postgres-data`).
- Final re-deploy on the healthy digest `cfefc456...` (`sha256:d7e99a01...`): both `smoke.sh` and `regression.sh` pass (`PASS`).
