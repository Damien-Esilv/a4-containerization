# TD02 - Building and publishing the API image

## 1. Dockerfile and build cache

I set up a multi-stage `Dockerfile` based on the pinned `python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b` image:
- `builder` stage installs `requirements.txt` into `/install` using `pip install --no-deps --require-hashes`.
- `runtime` stage creates non-root user `appuser` (`10001:10001`), copies `/install` to `/opt/app`, then copies `wsgi.py` and `app/` with `--chown=10001:10001`.
- Added OCI labels (`version`, `revision`, `source`), a `/healthz` `HEALTHCHECK`, and `CMD ["gunicorn", ...]` in exec-form so PID 1 handles `SIGTERM` directly.

For the cache test:
- **First build (`build-first.txt`)**: ran everything from scratch (base image pull + pip install with hash checks).
- **Second build (`build-second.txt`)**: all layers showed `CACHED`. Putting `COPY requirements.txt` before copying the Python code works as expected — changing app code later won't reinstall pip packages every time.

One small issue I hit along the way: `APP_VERSION` and `GIT_SHA` were initially only passed as `ARG`, so `/version` didn't see them at runtime. Adding them to `ENV` in the `runtime` stage fixed it (commit `2e11538`).

## 2. Container security & HTTP checks

`docker inspect` confirmed the container runs as `10001:10001` (non-root) and exposes port `8000/tcp`.

Testing the endpoints with `curl`:
- `GET /healthz`: `200 OK` (`{"application":"delivery-api","status":"ok"}`).
- `GET /readyz`: `503 Service Unavailable`. Expected for now since PostgreSQL isn't wired up until TD03.
- `GET /version` (`curl_version.txt`): `200 OK` with `{"application":"delivery-api","environment":"course-lab","git_sha":"2e1153808bc4cbf5f92e89ed547cb45092e54f29","version":"0.2.0"}`.

## 3. Publishing to GHCR

Pushed the image to GitHub Container Registry (`push.txt`) and pulled it back by its immutable digest (`pull-digest.txt`):

`ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`

Saved that exact reference in `release.env`. Running from the pulled digest returned the exact same `git_sha` (`2e1153808bc4cbf5f92e89ed547cb45092e54f29`) on `/version`.