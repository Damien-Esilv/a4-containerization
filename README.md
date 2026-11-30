# Containerization Technologies — ESILV A4 (2026–2027)

Dépôt unique regroupant les TDs de fondation Docker/DevOps et la mise en pratique dans un cas d'usage réel :

- **[PART1/](./PART1/)** — TDs 01 à 06 : architecture durcie 3 services (`proxy` → `delivery-api` → `postgres`), réseaux isolés (`edge` / `data`), secrets par fichier, backups PostgreSQL, scans Hadolint/Trivy, pipeline CI/CD GHCR et rollback par digest (`@sha256:...`).
- **[PART2/](./PART2/)** — **ParisRun** : application web de génération de tracés de course à pied dans Paris (circuits par monuments, GPS Art par formes géométriques snappées sur les rues via OSRM, export Google Maps / Apple Maps / GPX, persistance PostgreSQL) construite sur la même architecture Docker durcie.
