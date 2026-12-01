# TD01 - Running and inspecting a first container

## Step 0 & 1 - Setup and image pull

Checked the Docker setup in WSL2 first:

```console
antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ docker info --format 'server={{.Name}} os={{.OSType}}'
server=docker-desktop os=linux

antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ printf 'image=%s\nplatform=%s\n' "$NGINX_IMAGE" "$COURSE_IMAGE_PLATFORM"
image=nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705
platform=linux/amd64
```

Docker Desktop 4.92.0 (Engine 29.8.0) is up and running on `linux/amd64`. Pulling `$NGINX_IMAGE` with `--platform "$COURSE_IMAGE_PLATFORM"` worked right away and gave the exact pinned image ID `sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`. Using the `@sha256:...` digest instead of just `:1.29-alpine` is a bit verbose to read, but at least we know everyone gets the exact same image.

## Step 2 & 3 - Launch script and HTTP check

I wrote `scripts/td01-run.sh` to start `td01-web` cleanly with `course.lab=TD01`, `course.environment=course-lab`, `--restart no`, and `-p 127.0.0.1:8080:8080`. After `bash -n` passed, running `./scripts/td01-run.sh` started the container in the background.

`curl -i http://127.0.0.1:8080/` returned `HTTP/1.1 200 OK` with the default `Welcome to nginx!` HTML page (`896` bytes). It also loaded fine in Chrome on Windows.

## Step 4 - Processes, ports, and logs

Ran the inspection commands to check what was actually happening inside `td01-web`:

- `docker inspect --format 'id={{.Id}} state={{.State.Status}} image={{.Config.Image}}' td01-web`:
  `id=0a804b352383a7537a45fccc96ffe32c3c477ed2dbf587f13539a5d3c2a2cd1b state=running image=nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`
- `docker top td01-web` showed the nginx master process (`PID 888`) and 8 worker processes (`PID 934` to `941`) running under `statd` (non-root, since it's `nginx-unprivileged`).
- `docker port td01-web` printed `8080/tcp -> 127.0.0.1:8080`. So it only listens on loopback, not `0.0.0.0`.
- `docker logs --tail 30 td01-web` logged both requests with status `200`:
  - `172.17.0.1 - - [28/Sep/2026:16:59:28 +0000] "GET / HTTP/1.1" 200 896 "-" "Mozilla/5.0 ... Chrome/153.0.0.0 ..."`
  - `172.17.0.1 - - [28/Sep/2026:16:59:49 +0000] "GET / HTTP/1.1" 200 896 "-" "curl/8.5.0" "-"`

That covers the three things we needed to prove: the process is alive (`docker top`), the port is bound only to `127.0.0.1` (`docker port`), and HTTP traffic actually reaches nginx (`curl` + `docker logs`).

## Step 5 - Stop, start, remove, and recreate

Initial container ID: `0a804b352383a7537a45fccc96ffe32c3c477ed2dbf587f13539a5d3c2a2cd1b`.

1. **After `docker stop td01-web`**: status became `Exited (0)` in `docker ps -a`, and `curl http://127.0.0.1:8080/` failed with `Connection refused`. Logical, nothing is listening anymore. The image stayed in local cache.
2. **After `docker start td01-web`**: state went back to `running`, `curl` returned `200 OK` again, and the ID was still `0a804b352383a7537a45fccc96ffe32c3c477ed2dbf587f13539a5d3c2a2cd1b`.
3. **After `docker rm td01-web` and `./scripts/td01-run.sh`**: `docker image ls` confirmed the `nginxinc/nginx-unprivileged` image (`8059701048a6`, `47.8MB`) was still there. Recreating the container gave a brand-new ID: `107a6a9c6ace17a2c5f9573d811461169b00b3d2477f37185fe3320942461102`, and `curl` still returned `200 OK`.

Why did `start` keep the ID while `rm` + `run` changed it? Simply because `docker stop` only pauses/stops an existing container object on disk (its metadata and writable layer stay there), so `docker start` wakes up that same object. `docker rm` deletes it completely, and `docker run` builds a fresh container from the image with a new ID.

Cleaned up at the end (`docker stop td01-web && docker rm td01-web`) so port `8080` is free for TD02.
