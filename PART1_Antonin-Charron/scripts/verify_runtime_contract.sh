#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT="${COMPOSE_PROJECT_NAME:-docker-delivery}"
SECRET_PATH="${POSTGRES_PASSWORD_FILE:-/run/secrets/db_password.txt}"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

api_id="$(docker compose -p "$PROJECT" ps -q delivery-api)"
proxy_id="$(docker compose -p "$PROJECT" ps -q proxy)"
postgres_id="$(docker compose -p "$PROJECT" ps -q postgres)"

[[ -n "$api_id" && -n "$proxy_id" && -n "$postgres_id" ]] || fail "all three services (proxy, delivery-api, postgres) must be running"

# 1. Verify no Docker socket, privileged mode, or host namespaces on any service
for id in "$api_id" "$proxy_id" "$postgres_id"; do
  name="$(docker inspect --format '{{.Name}}' "$id")"
  [[ "$(docker inspect --format '{{.HostConfig.Privileged}}' "$id")" == "false" ]] || fail "$name must not run privileged"
  [[ "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$id")" != "host" ]] || fail "$name must not use host network"
  [[ "$(docker inspect --format '{{.HostConfig.PidMode}}' "$id")" != "host" ]] || fail "$name must not use host pid namespace"
  if docker inspect --format '{{json .Mounts}}' "$id" | grep -q 'docker\.sock'; then
    fail "$name must not mount docker.sock"
  fi
  if docker inspect --format '{{json .Config.Env}}' "$id" | grep -qE '"POSTGRES_PASSWORD='; then
    fail "$name must not pass raw POSTGRES_PASSWORD in environment"
  fi
  docker inspect --format '{{json .HostConfig.SecurityOpt}}' "$id" | grep -q 'no-new-privileges:true' \
    || fail "$name missing no-new-privileges:true"
  [[ "$(docker inspect --format '{{.HostConfig.Memory}}' "$id")" -gt 0 ]] || fail "$name missing memory limit"
  [[ "$(docker inspect --format '{{.HostConfig.PidsLimit}}' "$id")" -gt 0 ]] || fail "$name missing pids limit"
done

# 2. Verify host port publication: ONLY proxy on 127.0.0.1:8080; API & postgres unpublished
[[ "$(docker inspect --format '{{json .HostConfig.PortBindings}}' "$api_id")" == "{}" ]] \
  || fail "delivery-api must not publish host ports"
[[ "$(docker inspect --format '{{json .HostConfig.PortBindings}}' "$postgres_id")" == "{}" ]] \
  || fail "postgres must not publish host ports"
proxy_port="$(docker compose -p "$PROJECT" port proxy 8080)"
[[ "$proxy_port" == "127.0.0.1:8080" ]] || fail "proxy must bind exclusively to 127.0.0.1:8080 (observed: $proxy_port)"

# 3. Verify API and proxy strict least-privilege controls
for id in "$api_id" "$proxy_id"; do
  name="$(docker inspect --format '{{.Name}}' "$id")"
  [[ "$(docker inspect --format '{{.HostConfig.ReadonlyRootfs}}' "$id")" == "true" ]] \
    || fail "$name must have ReadonlyRootfs=true"
  docker inspect --format '{{json .HostConfig.CapDrop}}' "$id" | grep -q '"ALL"' \
    || fail "$name must drop ALL capabilities"
  cap_eff="$(docker exec "$id" sh -c 'awk "/^CapEff:/ {print \$2}" /proc/1/status')"
  [[ "$cap_eff" == "0000000000000000" ]] || fail "$name CapEff expected 0000000000000000, observed $cap_eff"
  nnp="$(docker exec "$id" sh -c 'awk "/^NoNewPrivs:/ {print \$2}" /proc/1/status')"
  [[ "$nnp" == "1" ]] || fail "$name NoNewPrivs expected 1, observed $nnp"
done

# 4. Verify non-root execution identities
api_uid="$(docker exec "$api_id" id -u)"
[[ "$api_uid" == "10001" ]] || fail "delivery-api must run as UID 10001 (observed: $api_uid)"
proxy_uid="$(docker exec "$proxy_id" id -u)"
[[ "$proxy_uid" != "0" ]] || fail "proxy must run non-root (observed UID 0)"

# 5. Verify secret file mount readability on API (without printing content)
docker exec "$api_id" test -r "$SECRET_PATH" || fail "delivery-api cannot read secret file $SECRET_PATH"

# 6. Verify immutable digest image reference on API and proxy
api_image="$(docker inspect --format '{{.Config.Image}}' "$api_id")"
[[ "$api_image" == ghcr.io/*@sha256:* ]] || fail "delivery-api image must be pinned by GHCR digest (observed: $api_image)"
proxy_image="$(docker inspect --format '{{.Config.Image}}' "$proxy_id")"
[[ "$proxy_image" == *@sha256:* ]] || fail "proxy image must be pinned by digest (observed: $proxy_image)"

# 7. Verify network segmentation: proxy on edge only (not data), postgres on data only (not edge)
proxy_nets="$(docker inspect --format '{{json .NetworkSettings.Networks}}' "$proxy_id")"
echo "$proxy_nets" | grep -q "${PROJECT}_edge" || fail "proxy must be attached to ${PROJECT}_edge"
if echo "$proxy_nets" | grep -q "${PROJECT}_data"; then
  fail "proxy must NOT be attached to ${PROJECT}_data"
fi
pg_nets="$(docker inspect --format '{{json .NetworkSettings.Networks}}' "$postgres_id")"
echo "$pg_nets" | grep -q "${PROJECT}_data" || fail "postgres must be attached to ${PROJECT}_data"
if echo "$pg_nets" | grep -q "${PROJECT}_edge"; then
  fail "postgres must NOT be attached to ${PROJECT}_edge"
fi

printf 'PASS: runtime security contract verified for proxy, delivery-api, and postgres\n'
