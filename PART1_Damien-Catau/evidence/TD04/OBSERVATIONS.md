# TD04 — Compose Operations, Reverse Proxy and Incident Repair

## Step 1 — Turn the TD3 runtime into one Compose model
- Verified labels on the previous TD03 containers (`delivery-api`, `postgres`) and the `td03-private` network, then removed only those containers and the old network while keeping data and secrets intact in `td03-postgres-data` and `td03-postgres-secret`.
- Completed [`compose.yaml`](../../compose.yaml) with the three services (`postgres`, `delivery-api`, `proxy`), two isolated networks (`edge` between `proxy` and `delivery-api`, and `data` with `internal: true` between `delivery-api` and `postgres`), external TD03 volumes, `healthcheck` probes, `depends_on` (`condition: service_healthy`), `stop_grace_period` budgets, and CPU/RAM limits.
- Validated syntax and saved the resolved configuration to [`resolved-compose.yaml`](resolved-compose.yaml).

## Step 2 — Validate, start and record known-good behavior
- Started the stack via `docker compose --env-file release.env -p docker-delivery up -d`.
- All three containers (`docker-delivery-postgres-1`, `docker-delivery-delivery-api-1`, `docker-delivery-proxy-1`) reached `Up (healthy)` ([`compose-ps.txt`](compose-ps.txt)).
- Only the `proxy` service publishes `127.0.0.1:8080:8080` on the host; `delivery-api` (`8000/tcp`) and `postgres` (`5432/tcp`) remain strictly internal.

## Step 3 — Reproduce and diagnose the supplied proxy incident
- **Why use a reverse proxy:** a reverse proxy (Nginx here) sits in front of backend applications, receives client requests, and forwards them to internal services. Key benefits:
  1. **Single entry point & isolation:** only the proxy is exposed on the host (`127.0.0.1:8080`), shielding the API and database from direct access.
  2. **Security & control:** centralized HTTPS/TLS termination, hiding internal stack headers (`server_tokens off`), request filtering, and bounded timeouts.
  3. **Observability & routing:** unified access/error logs (`access_log`, `error_log`), standard forwarding headers (`X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`), and load balancing if API replicas scale.
- **Reproduced incident:** `GET /healthz` and `GET /readyz` on `http://127.0.0.1:8080` returned `HTTP/1.1 503 Service Temporarily Unavailable` ([`proxy-503-before.txt`](proxy-503-before.txt)).
- **Root cause:** in [`nginx/nginx.conf`](../../nginx/nginx.conf), the `location /` block intentionally contained `return 503;` instead of proxying traffic to `delivery-api:8000`.

## Step 4 — Repair the smallest justified part and replay
- Targeted fix in [`nginx/nginx.conf`](../../nginx/nginx.conf):
  - Added a `location /` block with `proxy_pass $api_upstream;` (`http://delivery-api:8000`), `Host` / `X-Real-IP` / `X-Forwarded-*` headers, and bounded timeouts (`proxy_connect_timeout 3s`, `proxy_read_timeout 10s`, `proxy_send_timeout 10s`).
  - Configured Docker's internal DNS resolver (`resolver 127.0.0.11 valid=10s ipv6=off;`) with a `$api_upstream` variable: this prevents Nginx from caching `delivery-api`'s IP at startup and ensures the proxy keeps working even after `delivery-api` is recreated.
- Validated syntax (`nginx -t`) and restarted the proxy: `/healthz`, `/readyz`, and `/api/items` return `200 OK` via `127.0.0.1:8080` and remain reachable after `--force-recreate` on `delivery-api` (`proxy-healthz-after.txt`, `proxy-readyz-after.txt`, `proxy-readyz-after-recreate.txt`).

## Step 5 — Checkpoint & Architecture Note

> **Note — Difference between `Dockerfile` (Containerfile) and `compose.yaml`:**
> - **`Dockerfile` (or `Containerfile`)** describes **how to build a single image**: base image (`FROM`), dependencies (`RUN`), code (`COPY`), runtime user (`USER`), and launch command (`ENTRYPOINT`). It does not manage inter-service networks or persistent multi-container volumes.
> - **`compose.yaml`** describes **how to run and wire multiple containers together** from pre-built (or built) images: it orchestrates services (`postgres`, `delivery-api`, `proxy`), isolated networks (`edge`, `data`), shared volumes and secrets, startup ordering (`depends_on` + `healthcheck`), and host-exposed ports.
