# TD04 - Compose Operations, Reverse Proxy and Incident Repair

## Step 1 - Turn the TD3 runtime into one Compose model
- Checked the labels of the old TD03 containers (`delivery-api`, `postgres`) and the `td03-private` network, then deleted only those containers and the old network while keeping data and secrets intact in `td03-postgres-data` and `td03-postgres-secret`.
- Completed `compose.yaml` with the 3 services (`postgres`, `delivery-api`, `proxy`), two isolated networks (`edge` between `proxy` and `delivery-api`, and `data` with `internal: true` between `delivery-api` and `postgres`), external TD03 volumes, `healthcheck`, `depends_on` (`condition: service_healthy`), `stop_grace_period`, and CPU/RAM limits.
- Checked syntax and saved the resolved config in `resolved-compose.yaml`.

## Step 2 - Validate, start and record known-good behavior
- Started the stack with `docker compose --env-file release.env -p docker-delivery up -d`.
- All 3 containers (`docker-delivery-postgres-1`, `docker-delivery-delivery-api-1`, `docker-delivery-proxy-1`) are `Up (healthy)` (`compose-ps.txt`).
- Only `proxy` publishes `127.0.0.1:8080:8080` on the host; `delivery-api` (`8000/tcp`) and `postgres` (`5432/tcp`) stay internal.

## Step 3 - Reproduce and diagnose the supplied proxy incident
- Why use a reverse proxy: a reverse proxy (Nginx here) sits in front of backend apps, receives client requests, and forwards them to internal services. Main benefits:
  1. Single entry point and isolation: only the proxy is exposed on the host (`127.0.0.1:8080`), protecting the API and database from direct access.
  2. Security and control: central HTTPS/TLS, hiding internal stack info (`server_tokens off`), request filtering, and timeouts.
  3. Observability and routing: unified access/error logs (`access_log`, `error_log`), standard headers (`X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`), and load balancing if we run multiple API instances.
- Incident reproduced: `GET /healthz` and `GET /readyz` on `http://127.0.0.1:8080` returned `HTTP/1.1 503 Service Temporarily Unavailable` (`proxy-503-before.txt`).
- Cause found: in `nginx/nginx.conf`, the `location /` block had `return 503;` instead of forwarding traffic to `delivery-api:8000`.

## Step 4 - Repair the smallest justified part and replay
- Targeted fix in `nginx/nginx.conf`:
  - Added a `location /` block with `proxy_pass $api_upstream;` (`http://delivery-api:8000`), `Host` / `X-Real-IP` / `X-Forwarded-*` headers, and bounded timeouts (`proxy_connect_timeout 3s`, `proxy_read_timeout 10s`, `proxy_send_timeout 10s`).
  - Added Docker internal DNS (`resolver 127.0.0.11 valid=10s ipv6=off;`) with the `$api_upstream` variable: this stops Nginx from caching `delivery-api`'s IP at startup so it keeps working even if `delivery-api` is recreated.
- Checked syntax (`nginx -t`) and restarted the proxy: `/healthz`, `/readyz`, and `/api/items` return `200 OK` via `127.0.0.1:8080`, and still work after `--force-recreate` of `delivery-api` (`proxy-healthz-after.txt`, `proxy-readyz-after.txt`, `proxy-readyz-after-recreate.txt`).

## Step 5 - Difference between Dockerfile and compose.yaml
- `Dockerfile` (or `Containerfile`) describes how to build one image: base image (`FROM`), dependencies (`RUN`), code (`COPY`), user (`USER`), and startup command (`ENTRYPOINT`). It does not manage networks between services or persistent volumes.
- `compose.yaml` describes how to run and connect multiple containers together from images: services (`postgres`, `delivery-api`, `proxy`), isolated networks (`edge`, `data`), shared volumes and secrets, startup order (`depends_on` + `healthcheck`), and host ports.
