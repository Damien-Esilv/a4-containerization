# TD04 - Compose stack and proxy incident repair

## 1. Baseline Compose setup

Moved the TD03 setup into `compose.yaml` (`docker-delivery` project) with three services: `proxy`, `delivery-api`, and `postgres`, reusing the existing external volumes `td03-postgres-data` and `td03-postgres-secret`.

- `docker compose -p docker-delivery config` passed and was saved to `resolved-compose.yaml`.
- `delivery-api` runs the pinned digest from `release.env` (`ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03`, `known-good-sha` commit `d06cea538513434220e855c38c77a9bdc5100a2f`).
- Before the incident, `/healthz`, `/readyz`, and `/version` (`git_sha: 2e1153808bc4cbf5f92e89ed547cb45092e54f29`, `version: 0.2.0`) all returned `200 OK`, and the TD03 marker item (`id=34`, `"api-synthetic-item"`) was still in `baseline-item.json`.

## 2. The 502 incident

At `2026-10-02T14:18:22Z` (`incident-start.txt`), calling `GET http://127.0.0.1:8080/healthz` suddenly returned **`502 Bad Gateway`** (`incident-status.txt`, `incident-body.txt` 157 bytes).

Yet `docker compose ps --all` still showed `delivery-api` and `postgres` as `Up (healthy)` (`incident-ps.txt`). Checking `incident-proxy-logs.txt` immediately pointed to the issue:

`connect() failed (111: Connection refused) while connecting to upstream, ... upstream: "http://172.18.0.3:8001/healthz"`

And `proxy-diff.txt` confirmed it: `nginx/nginx.conf` had been changed from `proxy_pass http://delivery-api:8000;` to `proxy_pass http://delivery-api:8001;`.

## 3. Quick checks before touching anything

Before editing `nginx.conf`, I ruled out the other layers:
1. **PostgreSQL** (`incident-postgres-check.txt`): `pg_isready -U delivery -d delivery` -> `accepting connections`.
2. **API directly** (`incident-internal-api-check.txt`): hitting `http://delivery-api:8000/healthz` from inside the Compose network returned `200 OK` (`{"application":"delivery-api","status":"ok"}`).
3. **API logs** (`incident-api-logs.txt`): clean, no Gunicorn crash or traceback.

So DNS resolution worked (`delivery-api` resolved to `172.18.0.3`), and both the API and DB were fine. Nginx was simply trying to connect to port `8001` where nothing is listening.

## 4. Minimal fix and re-test

I reverted only the `proxy_pass` line back to `http://delivery-api:8000;` in `nginx/nginx.conf` and recreated just the `proxy` container:

```bash
docker compose -p docker-delivery up --detach --no-build --no-deps --force-recreate --wait --wait-timeout 120 proxy
```

`delivery-api` and `postgres` weren't restarted (`ps-final.txt` shows ~1h uptime for them vs ~3 min for `proxy`), and the volumes stayed untouched.

Replaying the checks through `127.0.0.1:8080`:
- `/healthz`: `200` (`{"application":"delivery-api","status":"ok"}`)
- `/readyz`: `200` (`{"dependency":"postgres","status":"ready"}`)
- `/version`: `200` (`git_sha: 2e1153808bc4cbf5f92e89ed547cb45092e54f29`, `version: 0.2.0`)
- Only `proxy` binds `127.0.0.1:8080` (`proxy-port.txt`); `delivery-api` and `postgres` have empty `PortBindings: {}` (`audit-results.txt`).
- `bash scripts/regression.sh` passed and still read TD03 item `id=34` (`regression-check.txt`).

## 5. What wasn't covered yet

This lab focused on Compose orchestration and debugging the proxy config. Full least-privilege hardening (`read_only`, `cap_drop: ALL`, separate `edge`/`data` networks) is done in TD05, and things like TLS termination or multi-instance failover are out of scope here.
