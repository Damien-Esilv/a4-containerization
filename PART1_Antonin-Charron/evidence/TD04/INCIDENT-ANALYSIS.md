# Analyse d'incident — Erreur HTTP 502 / Proxy

## Symptôme observé
L'appel à `http://127.0.0.1:8080/healthz` renvoie un code HTTP 502 (Bad Gateway).

## Hypothèse
Le serveur mandataire (Nginx) est configuré avec une cible amont (`proxy_pass`) invalide, provoquant un refus de connexion réseau vers le backend `delivery-api`.

## Preuves
1. `evidence/TD04/incident-proxy-logs.txt` indique une erreur `connect() failed (111: Connection refused) while connecting to upstream`.
2. `evidence/TD04/incident-internal-api-check.txt` prouve que l'API répond en `HTTP 200 OK` en direct sur `http://delivery-api:8000/healthz`.
3. `evidence/TD04/incident-postgres-check.txt` confirme que PostgreSQL accepte les connexions.
4. `evidence/TD04/proxy-diff.txt` montre la modification non validée sur la directive de redirection dans `nginx/nginx.conf`.

## Alternative écartée
Défaillance du conteneur API ou de la base PostgreSQL. Cette hypothèse est invalidée car les conteneurs sont restés au statut `Up (healthy)` et ont répondu immédiatement aux requêtes d'inspection directes au sein du réseau privé.
