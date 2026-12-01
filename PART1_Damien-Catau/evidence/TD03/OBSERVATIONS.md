# TD03 — Runtime Contracts, Private Networking and Recoverable Data

## Step 1 — Prepare private resources and a file secret
- Created the private bridge network `td03-private` and the two named volumes `td03-postgres-data` and `td03-postgres-secret` with labels `course.lab=TD03` and `course.environment=course-lab`.
- **Password management & security:** the random password is stored in the `pg_password` file inside the dedicated Docker volume `td03-postgres-secret` (never committed to Git or baked into a Docker image). Its permissions are set to `0444` so it is readable only by PostgreSQL (`UID 999`) and the API (`UID 10001`), without write access from containers.

## Step 2 — Connect PostgreSQL and the API privately
- Reproducible script: [`scripts/td03-run.sh`](../../scripts/td03-run.sh) (with SQL initialization via `db/init/001-schema.sql` and CPU/RAM limits).
- **Access separation (network vs. volume):**
  - The `delivery-api` container **never mounts the `td03-postgres-data` volume**: it does not need to know about this volume or touch disk files. It communicates with PostgreSQL solely over the private `td03-private` network using internal DNS (`postgres:5432`).
  - Only the `postgres` container mounts `td03-postgres-data` at `/var/lib/postgresql/data` to read and write database files.
  - Both containers mount `td03-postgres-secret` read-only (`:ro`) at `/run/secrets` and receive the **file path** (`POSTGRES_PASSWORD_FILE=/run/secrets/pg_password`) instead of a plaintext password in an environment variable: the secret stays invisible in `docker inspect` and logs.
- No host ports published (`Ports: {}` verified in [`ports-inspect.txt`](ports-inspect.txt)).
- Internal probe on the private `td03-private` network: `GET http://delivery-api:8000/readyz` returns `{"dependency":"postgres","status":"ready"}` ([`readyz.txt`](readyz.txt)).

## Step 3 — Prove data survives container replacement
- Inserted an item via the API (`POST /api/items` → `{"id":1,"name":"td03-api-item"}`) and a marker row in PostgreSQL (`lab_marker` → `(1, 'TD03-PERSIST')`).
- Container IDs **before** removal:
  - `/postgres`: `2eee9d021696f68fe4ae903e9944ffef5abbc69cf3b33416730e7ce0499020f6`
  - `/delivery-api`: `3d8daab877d6afd1e0b4968f726e84a3df699abd7bc32566633fad7d18a9cfe2`
- After `docker stop` + `docker rm` on both containers and relaunching via `./scripts/td03-run.sh`, the IDs changed (**new containers**):
  - `/postgres`: `a00c36c6a7f3a819e2f877c0be83b8e83870055caeefb50558012488c19a1fc0`
  - `/delivery-api`: `ef892d5d25099fe744855f3166dbb93d63e0e07e243655682c8039aa0f84b184`
- Data (`td03-api-item` and `TD03-PERSIST`) remained intact ([`persistence.txt`](persistence.txt)) because `scripts/td03-run.sh` reattaches the new `postgres` container to the same named volume `td03-postgres-data` (while `delivery-api` resolves `postgres` via `td03-private` DNS).

## Step 4 — Make and test a backup on disposable data
- Ran [`scripts/backup.sh`](../../scripts/backup.sh) → SQL export written to [`backup.sql`](backup.sql) (`2.6K`).
- Removed containers **and** destroyed the `td03-postgres-data` volume (`docker volume rm td03-postgres-data`), recreated an empty volume, and relaunched via `./scripts/td03-run.sh` (new IDs: `fe17238d...` and `8a8f48e6...`).
- Verification before restore: `items` empty (`0 rows`), `lab_marker` does not exist.
- Ran [`scripts/restore.sh`](../../scripts/restore.sh) → full restoration verified in [`restore-check.txt`](restore-check.txt) (`td03-api-item` and `TD03-PERSIST` recovered).

## Step 5 — Three distinct claims
1. **Network isolation and service discovery:** `delivery-api` reaches `postgres:5432` via internal DNS on `td03-private`, with no host ports published (`Ports: {}`) and no direct access to the database volume.
2. **Persistence via named volume:** replacing containers (`docker rm` + `td03-run.sh`, proven by changed IDs) does not destroy data because only `postgres` mounts `td03-postgres-data` at `/var/lib/postgresql/data`. A simple `docker restart` keeps the same container ID and would not prove survival after deletion.
3. **Logical backup recovery:** a named volume protects against container loss, but not against volume loss or corruption (`docker volume rm`, SQL error). The `backup.sh` (`pg_dump`) → `restore.sh` (`psql`) cycle proves the database can be rebuilt from a blank volume.
