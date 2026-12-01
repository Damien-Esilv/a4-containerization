# Incident Analysis — HTTP 502 on Proxy

## Symptom
`GET http://127.0.0.1:8080/healthz` returns `HTTP 502 Bad Gateway`.

## Root cause
In `nginx/nginx.conf`, `proxy_pass` was pointing to `http://delivery-api:8001` instead of port `8000` where Gunicorn actually listens. Nginx resolved `delivery-api` fine, then got `Connection refused` on port `8001`.

## Evidence
- `incident-proxy-logs.txt`: `connect() failed (111: Connection refused) while connecting to upstream ... http://172.18.0.3:8001/healthz`
- `incident-internal-api-check.txt`: `http://delivery-api:8000/healthz` returns `200 OK` directly inside the network
- `incident-postgres-check.txt`: PostgreSQL is accepting connections
- `proxy-diff.txt`: shows the `8000` -> `8001` change in `nginx/nginx.conf`

## Ruled out
API or PostgreSQL crash — both stayed `Up (healthy)` and answered direct internal probes with no errors in the logs.
