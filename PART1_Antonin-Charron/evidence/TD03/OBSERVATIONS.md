# TD03 - Private networking, secrets, and persistent data

## 1. Private network and resource limits

Connected `postgres` and `delivery-api` on the private bridge network `td03-private` via `scripts/td03-run.sh`. The API talks to PostgreSQL using `postgres:5432` through Docker's internal DNS, so there is no hardcoded IP anywhere.

Both images are pinned by digest:
- API: `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03` (from `release.env`)
- Postgres: `postgres:16-alpine@sha256:1a66d744c1b459e13b05a8fca341da84cb63383e99ce262210efee5a319d4551` (from `versions.env`)

Also set explicit limits (`512m` / `1.0` CPU / `100` PIDs for `postgres`, `256m` / `0.5` CPU / `50` PIDs for `delivery-api`) and `--restart=unless-stopped`.

From an ephemeral `curlimages/curl` container on `td03-private`, `GET http://delivery-api:8000/readyz` returned `200 OK` with `{"dependency":"postgres","status":"ready"}` (`curl_readyz.txt`, `readyz-check.txt`).

## 2. No host ports & file-based secret

Checked `docker inspect --format '{{json .HostConfig.PortBindings}}'` for both containers:
- `postgres`: `{"5432/tcp":null}` (`ports_postgres.txt`, `postgres-ports.json`)
- `delivery-api`: `{"8000/tcp":null}` (`ports_api.txt`, `api-ports.json`)

Nothing is exposed on the host.

For the database password, instead of passing `-e POSTGRES_PASSWORD=...` (which shows up in `docker inspect` and shell history), I stored it in the `td03-postgres-secret` volume and mounted it read-only (`:ro`) at `/run/secrets/db_password.txt` in both containers. Both read `POSTGRES_PASSWORD_FILE=/run/secrets/db_password.txt`, and `secrets/` stays out of Git and Docker builds.

## 3. Proving data survives container replacement

Inserted a test item through the API (`POST /api/items` with `"api-synthetic-item"`). It came back with ID `34`:
`{"id":34,"name":"api-synthetic-item","created_at":"Fri, 02 Oct 2026 11:46:06 GMT"}` (`active-api-records.json`).
Direct SQL query also showed `34|api-synthetic-item` (`active-db-record.txt`).

Then I force-removed both containers (`docker rm -f postgres delivery-api`) and relaunched everything with `scripts/td03-run.sh`, which created brand-new container IDs. Querying `GET /api/items/34` and the `items` table afterwards returned the exact same row.

A simple `docker restart` wouldn't prove much here because it keeps the container's writable layer intact. Running `docker rm -f` wipes that layer completely, so having row `34` still there proves the data really lives in the named volume `td03-postgres-data` (`/var/lib/postgresql/data`).

## 4. Backup and isolated restore test

Ran a hot backup with `pg_dump -F c` into `backups/td03.dump` and logged its SHA-256 hash (`backup-checksum.txt`):
`4bf712af7e5537e1ff8e99868dea94596271efcbba7f954364d6a628fa8ac9f5  backups/td03.dump`
`pg_restore --list` showed 11 entries (`public.items`, `items_id_seq`, `items_pkey`, etc. in `backup-toc.txt`).

To test restoring without risking the live database, I spun up a separate `postgres-restore` container with a throwaway volume `td03-postgres-restore-data` and `--network none`. Restoring `td03.dump` took **0.84 seconds**, and row `34` (`api-synthetic-item`) came back cleanly. Meanwhile, the main `postgres` container stayed up (`accepting connections` in `postgres-status.txt`). Removed `postgres-restore` and its temp volume right after.

## 5. Limits of this backup

Having a named volume protects against losing a container, not against deleting the volume or running a bad `DROP TABLE`. The `pg_dump` snapshot covers everything up to `2026-10-02 12:25:16 UTC`, which means any writes after that timestamp would be lost without WAL archiving (PITR). Also, `backups/td03.dump` sits on the same host disk, so in a real setup it would need to be copied off-site and encrypted.