# Containerization Technologies

## TD0 - Make Docker work

### Question
Did the image stop existing when the container's program ended?

### Answer
**No**, the image did not stop existing. 

When a container's program ends, the **container** stops running and enters an `Exited` state, but the underlying **image** remains saved on your system. It will continue to exist locally until you explicitly delete it using a command like `docker rmi`.

### Question 
Which object remains available for another run: the image or the removed container?

The **image** remains available for another run.

* **`docker rm td0-clock`** completely deletes that specific container instance and its writable layer. It cannot be started again.
* The underlying **image** (`alpine:3.22`) stays stored locally on your system, allowing you to use `docker run` again whenever you want to create a brand-new container from it.



## TD1 - Run and understand one web container

### Step 3 — Inspect the process and network path · 30 minutes
azureuser@A4ContainerizationTechnologies:~/project_starter/scripts$ docker ps --filter name=td01-web
docker ps -a --filter name=td01-web
docker inspect --format 'id={{.Id}} state={{.State.Status}} image={{.Config.Image}}' td01-web
docker top td01-web
docker port td01-web
docker logs --tail 30 td01-web
CONTAINER ID   IMAGE     COMMAND                  CREATED         STATUS         PORTS                    NAMES
473a6427290e   nginx     "/docker-entrypoint.…"   5 minutes ago   Up 5 minutes   127.0.0.1:8080->80/tcp   td01-web
CONTAINER ID   IMAGE     COMMAND                  CREATED         STATUS         PORTS                    NAMES
473a6427290e   nginx     "/docker-entrypoint.…"   5 minutes ago   Up 5 minutes   127.0.0.1:8080->80/tcp   td01-web
id=473a6427290eb5d2b3e5b8cb982d9a6a695f98bd9e632c7bc6db659a0296c9d7 state=running image=nginx
UID                 PID                 PPID                C                   STIME               TTY                 TIME                CMD
root                14695               14671               0                   16:02               ?                   00:00:00            nginx: master process nginx -g daemon off;
message+            14760               14695               0                   16:02               ?                   00:00:00            nginx: worker process
message+            14761               14695               0                   16:02               ?                   00:00:00            nginx: worker process
80/tcp -> 127.0.0.1:8080
/docker-entrypoint.sh: /docker-entrypoint.d/ is not empty, will attempt to perform configuration
/docker-entrypoint.sh: Looking for shell scripts in /docker-entrypoint.d/
/docker-entrypoint.sh: Launching /docker-entrypoint.d/10-listen-on-ipv6-by-default.sh
10-listen-on-ipv6-by-default.sh: info: Getting the checksum of /etc/nginx/conf.d/default.conf
10-listen-on-ipv6-by-default.sh: info: Enabled listen on IPv6 in /etc/nginx/conf.d/default.conf
/docker-entrypoint.sh: Sourcing /docker-entrypoint.d/15-local-resolvers.envsh
/docker-entrypoint.sh: Launching /docker-entrypoint.d/20-envsubst-on-templates.sh
/docker-entrypoint.sh: Launching /docker-entrypoint.d/30-tune-worker-processes.sh
/docker-entrypoint.sh: Configuration complete; ready for start up
2026/09/29 16:02:51 [notice] 1#1: using the "epoll" event method
2026/09/29 16:02:51 [notice] 1#1: nginx/1.31.6
2026/09/29 16:02:51 [notice] 1#1: built by gcc 14.2.0 (Debian 14.2.0-19) 
2026/09/29 16:02:51 [notice] 1#1: OS: Linux 6.17.0-1022-azure
2026/09/29 16:02:51 [notice] 1#1: getrlimit(RLIMIT_NOFILE): 1024:524288
2026/09/29 16:02:51 [notice] 1#1: start worker processes
2026/09/29 16:02:51 [notice] 1#1: start worker process 29
2026/09/29 16:02:51 [notice] 1#1: start worker process 30
172.17.0.1 - - [29/Sep/2026:16:07:44 +0000] "GET / HTTP/1.1" 200 896 "-" "curl/8.5.0" "-"
azureuser@A4ContainerizationTechnologies:~/project_starter/scripts$ 


### Step 4 — Predict, stop, start, remove and recreate · 55 minutes

The ID will remain the same, the `docker ps -a` status will change to `Exited`, the HTTP request (curl) will fail, and the image will remain available.

azureuser@A4ContainerizationTechnologies:~$ docker ps --filter name=td01 -q
473a6427290e
azureuser@A4ContainerizationTechnologies:~$ docker ps -a --filter name=td1
curl http://127.0.0.1:8080
CONTAINER ID   IMAGE     COMMAND   CREATED   STATUS    PORTS     NAMES
curl: (7) Failed to connect to 127.0.0.1 port 8080 after 0 ms: Couldn't connect to server
azureuser@A4ContainerizationTechnologies:~$ 

So it's logical that we can't acces to the port and the container since we have juste closed it.

So when i delete the container the image is still there and when i recreate it the id of the container changed. And the curl is execly the same since we didn't change anything.

### Step 5 — Check and leave a clean host · 45 minutes
Explain why start preserved the ID while recreation changed it.
The id is linked to the container so if you open the same container you open the same id, but if you create a new one the id is a new one too. THe ids are immutable.

