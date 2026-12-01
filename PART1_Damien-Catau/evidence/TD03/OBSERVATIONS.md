# TD03 - Runtime Contracts, Private Networking and Recoverable Data

## Step 1 - Prepare private resources and a file secret
- Created the private bridge network `td03-private` and the two named volumes `td03-postgres-data` and `td03-postgres-secret` with labels `course.lab=TD03` and `course.environment=course-lab`.
- Password management and security: the random password is stored in the `pg_password` file inside the Docker volume `td03-postgres-secret` (never committed to Git or put in a Docker image). Permissions are set to `0444` so only PostgreSQL (`UID 999`) and the API (`UID 10001`) can read it, and containers cannot modify it.

## Step 2 - Connect PostgreSQL and the API privately
- Repeatable script: `scripts/td03-run.sh` (with SQL init from `db/init/001-schema.sql`, plus CPU and RAM limits).
- Separation of access (network vs volume):
  - `delivery-api` never mounts `td03-postgres-data`: it does not need to access database files on disk. It talks to PostgreSQL only over the `td03-private` network using internal DNS (`postgres:5432`).
  - Only `postgres` mounts `td03-postgres-data` at `/var/lib/postgresql/data` to read and write database files.
  - Both containers mount `td03-postgres-secret` read-only (`:ro`) at `/run/secrets` and get the file path (`POSTGRES_PASSWORD_FILE=/run/secrets/pg_password`) instead of a plaintext env variable, so the password does not appear in `docker inspect` or logs.
- No host ports published (`Ports: {}` checked in `ports-inspect.txt`).
- Internal check on `td03-private`: `GET http://delivery-api:8000/readyz` returns `{"dependency":"postgres","status":"ready"}` (`readyz.txt`).

## Step 3 - Prove data survives container replacement
- Inserted one item via the API (`POST /api/items` -> `{"id":1,"name":"td03-api-item"}`) and one marker row in PostgreSQL (`lab_marker` -> `(1, 'TD03-PERSIST')`).
- Container IDs before removal:
  - `/postgres`: `2eee9d021696f68fe4ae903e9944ffef5abbc69cf3b33416730e7ce0499020f6`
  - `/delivery-api`: `3d8daab877d6afd1e0b4968f726e84a3df699abd7bc32566633fad7d18a9cfe2`
- After `docker stop` + `docker rm` on both containers and rerunning `./scripts/td03-run.sh`, the IDs changed (new containers):
  - `/postgres`: `a00c36c6a7f3a819e2f877c0be83b8e83870055caeefb50558012488c19a1fc0`
  - `/delivery-api`: `ef892d5d25099fe744855f3166dbb93d63e0e07e243655682c8039aa0f84b184`
- The data (`td03-api-item` and `TD03-PERSIST`) is still there (`persistence.txt`) because `scripts/td03-run.sh` attaches the new `postgres` container to the same named volume `td03-postgres-data` (and `delivery-api` finds `postgres` via `td03-private` DNS).

## Step 4 - Make and test a backup on disposable data
- Ran `scripts/backup.sh` -> exported SQL to `evidence/TD03/backup.sql` (`2.6K`).
- Removed the containers and deleted the `td03-postgres-data` volume (`docker volume rm td03-postgres-data`), created a new empty volume, and relaunched `./scripts/td03-run.sh` (new IDs: `fe17238d...` and `8a8f48e6...`).
- Check before restore: `items` is empty (`0 rows`) and `lab_marker` does not exist.
- Ran `scripts/restore.sh` -> full restore verified in `restore-check.txt` (`td03-api-item` and `TD03-PERSIST` are back).

## Step 5 - Three distinct claims
1. Network isolation and service discovery: `delivery-api` reaches `postgres:5432` via internal DNS on `td03-private`, with no host ports (`Ports: {}`) and no direct access to the database volume.
2. Persistence via named volume: replacing containers (`docker rm` + `td03-run.sh`, shown by the new IDs) does not delete data because only `postgres` mounts `td03-postgres-data` on `/var/lib/postgresql/data`. A simple `docker restart` would keep the same ID and would not prove survival after deletion.
3. Logical backup recovery: a named volume protects against losing a container, but not against losing or corrupting the volume itself (`docker volume rm`, SQL mistake). The `backup.sh` (`pg_dump`) -> `restore.sh` (`psql`) cycle proves we can rebuild the database from an empty volume.

## Notes on API/DB communication and password handling

1. The API (`delivery-api`) is the backend application running in its own container:
   - How does it talk to PostgreSQL? Over the network (SQL protocol on `postgres:5432`). So it does not need the data volume (`td03-postgres-data`).
   - Why does `postgres` need `td03-postgres-data`? To store database files permanently so they do not disappear when the `postgres` container is deleted or recreated.

2. How is the password managed and why is it secure?
   - Where is it stored? In a separate Docker volume `td03-postgres-secret`, inside a simple text file named `pg_password` (not in Git, not in VS Code workspace, and not in `td03-postgres-data`).
   - How do both containers read it? The script mounts `td03-postgres-secret` read-only (`:ro`) on both `postgres` and `delivery-api`, and each reads `pg_password` at startup.
   - Why is this secure?
     - No password in code or image: if we share the `Dockerfile` or code on GitHub, nobody sees the password.
     - No password in environment variables: passing `-e POSTGRES_PASSWORD=...` would make it readable in `docker inspect` or terminal history. With a file in a volume, it stays hidden.
     - Read-only (`:ro`) and strict permissions (`0444`): containers can only read the file, not modify or delete it.
