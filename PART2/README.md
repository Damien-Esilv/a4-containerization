# PART2 — ParisRun (Mise en application Docker)

Application web de génération de tracés de course à pied dans Paris, construite en conservant **à l'identique** l'architecture Docker durcie des TDs (`PART1/`).

## Fonctionnalités
- **Carte interactive de Paris** (Leaflet + tuiles OpenStreetMap/Carto) avec catalogue de 26 monuments/parcs emblématiques.
- **Mode Monuments** : génération de tracés piétons (**Boucle** ou **Départ → Arrivée**) calibrés autour d'une distance cible (2 à 25 km) via OSRM.
- **Mode Forme (GPS Art)** : placement, redimensionnement et rotation d'une forme (`Cœur`, `Étoile`, `Cercle`, `Triangle`, `Éclair`) sur Paris, calée (*snapped*) sur les vraies rues.
- **Exports** : ouverture directe de l'itinéraire piéton dans **Google Maps**, **Apple Maps**, ou téléchargement en **`.gpx`**.
- **Persistance PostgreSQL** : sauvegarde, consultation et suppression des anciens trajets dans la table `routes`.

## Architecture Docker (fidèle à PART1)

| Composant | PART1 (TD01–TD06) | PART2 (ParisRun) |
| --- | --- | --- |
| **Proxy frontal** | `proxy` (`nginx-unprivileged`, UID `101`, `127.0.0.1:8080`, `read_only`, `cap_drop: ALL`) | Identique + sert le frontend statique (`./frontend:ro`) et relaie `/api/*` |
| **API Backend** | `delivery-api` (Flask + Gunicorn, UID `10001`, `read_only`, `cap_drop: ALL`) | `parisrun-api` (mêmes contraintes, zéro nouvelle dépendance Python) |
| **Base de données** | `postgres` (`postgres:16-alpine`, réseau `data` `internal: true`, table `items`) | Identique, table dédiée `routes` |
| **Secrets & Réseaux** | Volume secret `:ro` (`POSTGRES_PASSWORD_FILE`), réseaux `edge` + `data` | Volume `paris-run-postgres-secret` `:ro`, réseaux `edge` + `data` |
| **Contrats** | `/healthz`, `/readyz`, `/version` | Conservés à l'identique + `/api/monuments`, `/api/routes*` |

## Démarrage rapide

```bash
cd PART2
./scripts/bootstrap.sh
docker build -t parisrun-api:local .
docker compose up -d --no-build
./scripts/smoke.sh
```

Ouvrir ensuite [http://127.0.0.1:8080](http://127.0.0.1:8080).

## Tests unitaires & Sauvegarde

```bash
# Tests unitaires (offline, OSRM & PostgreSQL mockés)
python3 -m pytest -q

# Backup / Restore PostgreSQL
./scripts/backup.sh
./scripts/restore.sh
```
