# PART2 — ParisRun (Real-World Docker Use Case)

Interactive web application for generating Paris running routes and GPS Art, built directly on the hardened 3-container Docker architecture from `PART1/`.

## Features
- **Interactive Paris Map** (Leaflet + OpenStreetMap tiles) with 30 curated iconic landmarks and parks.
- **Monuments Mode**: generates pedestrian running routes (**Loop** or **Start → Finish**) calibrated to a target distance (2 to 42 km) via OSRM.
- **GPS Art Shape Mode**: place, drag, resize, and rotate 10 high-finesse shapes (`Heart`, `Star`, `Circle`, `Triangle`, `Lightning`, `Eiffel Tower`, `Crown`, `Infinity`, `Diamond`, `Butterfly`) snapped onto real Paris streets.
- **Exports**: open routes directly in **Google Maps** or **Apple Maps** (walking directions), or download a **`.gpx`** track.
- **PostgreSQL Persistence**: save, browse, reload on the map, and delete past runs in the `routes` table.

## Docker Architecture (Preserved from PART1)

| Component | PART1 (TD01–TD06) | PART2 (ParisRun) |
| --- | --- | --- |
| **Reverse Proxy** | `proxy` (`nginx-unprivileged`, UID `101`, `127.0.0.1:8080`, `read_only`, `cap_drop: ALL`) | Same + serves static frontend (`./frontend:ro`) and proxies `/api/*` |
| **Backend API** | `delivery-api` (Flask + Gunicorn, UID `10001`, `read_only`, `cap_drop: ALL`) | `parisrun-api` (same hardening, zero extra Python dependencies) |
| **Database** | `postgres` (`postgres:16-alpine`, `data` network `internal: true`, `items` table) | Same, dedicated `routes` table |
| **Secrets & Networks** | `:ro` secret volume (`POSTGRES_PASSWORD_FILE`), `edge` + `data` networks | `paris-run-postgres-secret` `:ro`, `edge` + `data` networks |
| **Runtime Contracts** | `/healthz`, `/readyz`, `/version` | Preserved identically + `/api/monuments`, `/api/routes*` |

## Quickstart

```bash
cd PART2
./scripts/bootstrap.sh
docker build -t parisrun-api:local .
docker compose up -d --no-build
./scripts/smoke.sh
```

Then open [http://127.0.0.1:8080](http://127.0.0.1:8080).

## Unit Tests & Backup

```bash
# Offline unit tests (OSRM & PostgreSQL mocked)
python3 -m pytest -q

# PostgreSQL Backup / Restore
./scripts/backup.sh
./scripts/restore.sh
```
