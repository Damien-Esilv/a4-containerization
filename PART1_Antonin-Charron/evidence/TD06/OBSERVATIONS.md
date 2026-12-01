# TD06 - Delivery pipeline, CI/CD, and safe rollback

## 1. Baseline checks & runbook scripts

Before touching any release state, I captured the running digest from `release.env` into `previous-release.txt` at `2026-12-01T11:03:21Z`:
`ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`

Then I verified the live stack:
- `before-smoke.txt`: `PASS: liveness, readiness, and release-identity checks succeeded`.
- `before-regression.txt`: `regression.sh` verified release identity, confirmed TD03 item `34` is still intact, created item `67` (`regression-20261201T110334Z-9588`), recreated only `delivery-api`, and confirmed both items survived (`PASS`).

Also finished `scripts/deploy.sh`, `scripts/rollback.sh`, `scripts/regression.sh`, and `scripts/smoke.sh`. A few key safeguards in those scripts:
- **No mutable tags**: `validate_digest_ref` only accepts lowercase `ghcr.io/<owner>/<repo>@sha256:<64-hex>`. Testing `delivery-api:mutable-tag` failed immediately with `exit_code=1` (`mutable-rejected.txt`).
- **Atomic state tracking**: `deploy.sh` writes `deploy/state/pending-operation` before recreating `delivery-api`, then swaps `previous-image` and `current-image` only after everything passes. If a run gets interrupted, the pending marker blocks further deploys until inspected.
- **OCI revision check + auto-recovery**: `deploy.sh` pulls by digest (no local build), reads `org.opencontainers.image.revision` (40-char SHA), restarts only `delivery-api` with `--no-deps --force-recreate`, and runs `smoke.sh` + `verify_runtime_contract.sh`. If anything fails, it automatically rolls back to `previous_image`.
- **Rollback**: `rollback.sh` refuses a no-op if `current == previous`, brings back the previous digest without touching `postgres`, and runs `smoke.sh`, `verify_runtime_contract.sh`, and `regression.sh`.

## 2. CI workflow & GHCR package (`container-delivery-antonin.yml`)

After merging into `Damien-Esilv/a4-containerization` under `PART1_Antonin-Charron/`, the CI pipeline lives in `.github/workflows/container-delivery-antonin.yml` so it stays isolated from Damien's `PART1_Damien-Catau` workflow and `PART2`:

1. **`validate` job**: checks out code, installs hash-locked deps (`requirements-dev.txt`), runs `pytest -q`, scans delivery files with `scripts/scan_submission.sh`, and lints `Dockerfile` with pinned `hadolint:v2.14.0`.
2. **`build-publish` job** (only on `push` to `main`/`coursework`, with `packages: write`): logs into `ghcr.io` with `GITHUB_TOKEN`, builds `PART1_Antonin-Charron` for `linux/amd64` with `APP_VERSION`, `GIT_SHA`, and `SOURCE_URL`, and pushes `ghcr.io/damien-esilv/a4-containerization/delivery-api-antonin:<sha>`.
3. **Trivy + SBOM**: scans the pushed `@sha256:...` digest for `CRITICAL` fixed vulnerabilities (`exit-code: "1"`) and uploads `sbom-cyclonedx.json` as the `delivery-api-antonin-sbom` artifact. CI never deploys over SSH.

## 3. Local validation & current state

Verified locally in `PART1_Antonin-Charron/` before pushing:
- `scripts/scan_submission.sh` -> `PASS` (24 delivery files, no leaked secrets).
- `hadolint` on `Dockerfile` -> `exit 0`.
- `python -m pytest -q` (in `python:3.12-slim`) -> `9 passed in 0.12s`.
- `docker build --platform linux/amd64` -> built cleanly.

Note on live host replay: the baseline checks (`before-smoke.txt`, `before-regression.txt`) ran against the previous `antoninesilv/containerization` digest. Full `deploy.sh` / `rollback.sh` host replay against the new `ghcr.io/damien-esilv/a4-containerization/delivery-api-antonin@sha256:...` package still needs to be run once CI finishes publishing the package on GHCR (and once port `8080` is freed from the local test stack).
