# Evidence TD01 - Containerization Technologies

## Step 0: Environment Setup & Inspection

Commandes d'inspection de l'environnement :
```bash
docker version
docker info --format 'server={{.Name}} os={{.OSType}}'
printf 'image=%s\nplatform=%s\n' "$NGINX_IMAGE" "$COURSE_IMAGE_PLATFORM"
```

Observations / Outputs :
```console
antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ docker version
Client:
 Version:           29.8.0
 API version:       1.56
 Go version:        go1.26.8
 Git commit:        88096ef
 Built:             Thu Sep  3 21:49:51 2026
 OS/Arch:           linux/amd64
 Context:           default

Server: Docker Desktop 4.92.0 (240144)
 Engine:
  Version:          29.8.0
  API version:      1.56 (minimum version 1.40)
  Go version:       go1.26.8
  Git commit:       3ce5872
  Built:            Thu Sep  3 21:51:20 2026
  OS/Arch:          linux/amd64
  Experimental:     false
 containerd:
  Version:          v2.3.5
  GitCommit:        1294c24a7da8e5a793ed378161673abe94118892
 runc:
  Version:          1.5.1
  GitCommit:        v1.5.1-0-g8f2685a4
 docker-init:
  Version:          0.19.0
  GitCommit:        de40ad0

antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ docker info --format 'server={{.Name}} os={{.OSType}}'
server=docker-desktop os=linux

antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ printf 'image=%s\nplatform=%s\n' "$NGINX_IMAGE" "$COURSE_IMAGE_PLATFORM"
image=nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705
platform=linux/amd64
```

- **Validation :** Le démon Docker Desktop sous WSL2 est bien détecté avec un OS Linux hôte.
- **Immutabilité :** `$NGINX_IMAGE` référence un digest cryptographique précis (`@sha256:8059...`), garantissant la reproductibilité stricte de l'image.

---

## Step 1: Pull & Inspect Image

Commandes :
```bash
docker pull --platform "$COURSE_IMAGE_PLATFORM" "$NGINX_IMAGE"
docker image inspect --format 'image_id={{.Id}}' "$NGINX_IMAGE"
```

Outputs & Observations :
```console
antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ docker pull --platform "$COURSE_IMAGE_PLATFORM" "$NGINX_IMAGE"
docker.io/nginxinc/nginx-unprivileged@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705: Pulling from nginxinc/nginx-unprivileged
Digest: sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705
Status: Image is up to date for nginxinc/nginx-unprivileged@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705
docker.io/nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705

antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ docker image inspect --format 'image_id={{.Id}}' "$NGINX_IMAGE"
image_id=sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705
```

- **Validation :** L'image est téléchargée localement avec le digest correspondant et son identifiant unique est vérifié.

---

## Step 2: Running the Web Container

### Objectives
- Create a standalone reproducible launcher script `scripts/td01-run.sh`.
- Apply required labels (`course.lab=TD01`, `course.environment=course-lab`), disable restart policy (`--restart no`), and bind host `127.0.0.1:8080` to container port `8080`.

### Script Source Code (`scripts/td01-run.sh`)
```bash
#!/usr/bin/env bash
set -euo pipefail

# Déterminer la racine du projet quel que soit le dossier d'où est lancé le script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Charger les variables du cours si NGINX_IMAGE n'est pas déjà défini
if [ -z "${NGINX_IMAGE:-}" ]; then
  # shellcheck source=/dev/null
  . "${SCRIPT_DIR}/course-env.sh"
fi

# Lancement du conteneur
docker run -d \
  --name td01-web \
  --label course.lab=TD01 \
  --label course.environment=course-lab \
  --restart no \
  -p 127.0.0.1:8080:8080 \
  "$NGINX_IMAGE"
```

### Syntax Validation & Execution
```bash
chmod +x scripts/td01-run.sh
bash -n scripts/td01-run.sh
./scripts/td01-run.sh
```

---

## Step 3: Container Inspection & HTTP Verification

### Objectives
- Confirm the container is running and properly labeled.
- Verify HTTP response via curl and local browser on port 8080.

### Commands
```bash
docker ps --filter "name=td01-web" --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}"
docker inspect --format 'labels={{json .Config.Labels}}' td01-web
curl -i http://127.0.0.1:8080/
```

### Outputs & Observations
```console
antonin@DESKTOP-3955NVO:~/mon-projet-docker/project_starter$ curl -i http://127.0.0.1:8080/
HTTP/1.1 200 OK
Server: nginx/1.29.8
Date: Mon, 28 Sep 2026 16:59:49 GMT
Content-Type: text/html
Content-Length: 896
Last-Modified: Tue, 07 Apr 2026 12:09:53 GMT
Connection: keep-alive
ETag: "69d4f411-380"
Accept-Ranges: bytes

<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
<style>
html { color-scheme: light dark; }
body { width: 35em; margin: 0 auto;
font-family: Tahoma, Verdana, Arial, sans-serif; }
</style>
</head>
<body>
<h1>Welcome to nginx!</h1>
<p>If you see this page, nginx is successfully installed and working.
Further configuration is required for the web server, reverse proxy, 
API gateway, load balancer, content cache, or other features.</p>

<p>For online documentation and support please refer to
<a href="https://nginx.org/">nginx.org</a>.<br/>
To engage with the community please visit
<a href="https://community.nginx.org/">community.nginx.org</a>.<br/>
For enterprise grade support, professional services, additional 
security features and capabilities please refer to
<a href="https://f5.com/nginx">f5.com/nginx</a>.</p>

<p><em>Thank you for using nginx.</em></p>
</body>
</html>
```

### Conclusion
- Le conteneur `td01-web` répond correctement avec un statut HTTP `200 OK`.
- La page d'accueil d'NGINX non privilégié est également accessible depuis le navigateur hôte sur `http://127.0.0.1:8080/`.

---

## Step 4: Container Runtime State, Processes & Port Bindings

### 1. Inspection Commands & Captured Outputs

#### Running Container Status
```bash
docker ps --filter name=td01-web
docker ps -a --filter name=td01-web
```
Output :
```console
CONTAINER ID   IMAGE                                     COMMAND                  CREATED         STATUS         PORTS                      NAMES
0a804b352383   nginxinc/nginx-unprivileged:1.29-alpine   "/docker-entrypoint.…"   8 minutes ago   Up 7 minutes   127.0.0.1:8080->8080/tcp   td01-web
```

#### Detailed Identification & State
```bash
docker inspect --format 'id={{.Id}} state={{.State.Status}} image={{.Config.Image}}' td01-web
```
Output :
```console
id=0a804b352383a7537a45fccc96ffe32c3c477ed2dbf587f13539a5d3c2a2cd1b state=running image=nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705
```

#### Running Processes Inside Container
```bash
docker top td01-web
```
Output :
```console
UID                 PID                 PPID                C                   STIME               TTY                 TIME                CMD
statd               888                 865                 0                   16:59               ?                   00:00:00            nginx: master process nginx -g daemon off;
statd               934                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               935                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               936                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               937                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               938                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               939                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               940                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
statd               941                 888                 0                   16:59               ?                   00:00:00            nginx: worker process
```

#### Host Port Binding
```bash
docker port td01-web
```
Output :
```console
8080/tcp -> 127.0.0.1:8080
```

#### Container Access Logs (HTTP Proofs)
```bash
docker logs --tail 30 td01-web
```
Output :
```console
/docker-entrypoint.sh: Configuration complete; ready for start up
2026/09/28 16:59:11 [notice] 1#1: using the "epoll" event method
2026/09/28 16:59:11 [notice] 1#1: nginx/1.29.8
2026/09/28 16:59:11 [notice] 1#1: OS: Linux 6.6.87.2-microsoft-standard-WSL2
2026/09/28 16:59:11 [notice] 1#1: start worker processes
172.17.0.1 - - [28/Sep/2026:16:59:28 +0000] "GET / HTTP/1.1" 200 896 "-" "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/153.0.0.0 Safari/537.36" "-"
172.17.0.1 - - [28/Sep/2026:16:59:49 +0000] "GET / HTTP/1.1" 200 896 "-" "curl/8.5.0" "-"
```

### 2. Technical Observations & Proof Breakdown

- **Proof that the process is actually running :**
  - `docker top td01-web` (ainsi que `docker inspect --format '{{.State.Status}}' td01-web` qui renvoie `running`).
  - *Explication :* `docker top` inspecte directement la table des processus du noyau Linux pour le PID namespace du conteneur. Il prouve sans ambiguïté que le master process NGINX (PID 888) et ses worker processes sont vivants et actifs.

- **Proof of the host binding (Loopback validation) :**
  - `docker port td01-web` (et la colonne `PORTS` de `docker ps`).
  - *Explication :* La sortie `8080/tcp -> 127.0.0.1:8080` confirme que Docker n'écoute pas sur toutes les interfaces réseau (`0.0.0.0:8080` ou wildcard `:::8080`), mais restreint strictement l'accès à l'adresse de bouclage locale hôte `127.0.0.1`.

- **Proof that an HTTP request succeeds :**
  - `docker logs --tail 30 td01-web` combiné à la requête `curl -i http://127.0.0.1:8080/`.
  - *Explication :* Le journal interne de NGINX affiche explicitement des requêtes entrantes avec le code de statut standard HTTP 200 :
    - `172.17.0.1 - - [28/Sep/2026:16:59:28 +0000] "GET / HTTP/1.1" 200 896 ... Chrome/...` (accès navigateur)
    - `172.17.0.1 - - [28/Sep/2026:16:59:49 +0000] "GET / HTTP/1.1" 200 896 ... curl/8.5.0` (accès CLI curl)

---

## Step 5: Container Lifecycle & Runtime Verification

### 1. Lifecycle Experiment Predictions & Observations

#### Step A: Initial Baseline
- **Observed Initial Container ID:** `0a804b352383a7537a45fccc96ffe32c3c477ed2dbf587f13539a5d3c2a2cd1b`
- **Initial State:** `Up / running`
- **Image ID:** `sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705`

---

#### Step B: Stopping the Container (`docker stop td01-web`)
- **Prediction:** The container ID remains unchanged; status transitions to `Exited`; HTTP request to port 8080 fails; local image remains cached.
- **Commands:**
```bash
docker stop td01-web
docker ps -a --filter name=td01-web
curl -i http://127.0.0.1:8080/
```
- **Actual Outputs:**
```console
CONTAINER ID   IMAGE                                     COMMAND                  CREATED          STATUS                       PORTS     NAMES
0a804b352383   nginxinc/nginx-unprivileged:1.29-alpine   "/docker-entrypoint.…"   20 minutes ago   Exited (0) 5 seconds ago               td01-web
```
```console
curl: (7) Failed to connect to 127.0.0.1 port 8080 after 0 ms: Connection refused
```

---

#### Step C: Restarting the Container (`docker start td01-web`)
- **Prediction:** The container ID remains strictly identical to the original ID; state returns to `Up` (`running`); HTTP requests succeed with status 200.
- **Commands:**
```bash
docker start td01-web
docker inspect --format 'id={{.Id}} state={{.State.Status}}' td01-web
curl -i http://127.0.0.1:8080/
```
- **Actual Outputs:**
```console
id=0a804b352383a7537a45fccc96ffe32c3c477ed2dbf587f13539a5d3c2a2cd1b state=running
```
```console
HTTP/1.1 200 OK
Server: nginx/1.29.8
Date: Mon, 28 Sep 2026 17:05:12 GMT
Content-Type: text/html
Content-Length: 896
```
- **Observation:** The ID was preserved across the stop/start cycle.

---

#### Step D: Removing and Recreating via Script
- **Prediction:** After `docker rm`, running `scripts/td01-run.sh` will allocate a brand-new container ID; the image remains present locally; HTTP request succeeds on port 8080.
- **Commands:**
```bash
docker stop td01-web
docker rm td01-web
docker image ls "$NGINX_IMAGE"
./scripts/td01-run.sh
docker inspect --format 'id={{.Id}} image={{.Config.Image}} state={{.State.Status}}' td01-web
curl -i http://127.0.0.1:8080/
```
- **Actual Outputs:**
```console
REPOSITORY                    TAG           IMAGE ID       CREATED        SIZE
nginxinc/nginx-unprivileged   1.29-alpine   8059701048a6   2 weeks ago    47.8MB
```
```console
id=107a6a9c6ace17a2c5f9573d811461169b00b3d2477f37185fe3320942461102 image=nginxinc/nginx-unprivileged:1.29-alpine@sha256:8059701048a6cc7d64e8ab2812a44be70161bfa9ecfc01d69e95b8ff2a648705 state=running
```
```console
HTTP/1.1 200 OK
Server: nginx/1.29.8
```

---

### 2. Technical Explanations

#### Why `docker start` preserved the ID while recreation changed it
`docker start` operates on an existing, inactive container instance already registered in the Docker daemon storage. Its metadata, read-write layer, and container ID are persisted on disk during a stop.

Deleting the container (`docker rm`) destroys this entity. Invoking `docker run` via `scripts/td01-run.sh` instructs the Docker daemon to instantiate a completely new container instance from the immutable image layer, assigning a new cryptographic container ID.

#### Proof Command Classifications
- **Process execution proof:** `docker top td01-web` and `docker inspect --format '{{.State.Status}}' td01-web` prove that the master and worker NGINX processes are actively running under the Linux kernel.
- **Host binding proof:** `docker port td01-web` and `docker ps` show `127.0.0.1:8080->8080/tcp`, demonstrating strict binding to the loopback interface rather than a wildcard (`0.0.0.0`).
- **HTTP success proof:** `curl -i http://127.0.0.1:8080/` (returning `HTTP/1.1 200 OK`) and the corresponding entry in `docker logs td01-web` prove end-to-end HTTP request handling.

---

### 3. Final Teardown for TD02
```bash
docker stop td01-web
docker rm td01-web
```
- Host port 8080 is confirmed clear and ready for TD02.
- Script `scripts/td01-run.sh` and pinned base image `nginxinc/nginx-unprivileged` remain cached.
