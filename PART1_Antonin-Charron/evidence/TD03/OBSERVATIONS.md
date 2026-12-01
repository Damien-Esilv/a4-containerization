# TD03 — Observations et validation d'architecture : Données privées, persistantes et restaurables

## 1. Accessibilité privée, isolation réseau et dimensionnement
- **Appartenance réseau et isolation :** Les conteneurs `postgres` et `delivery-api` sont rattachés exclusivement au réseau de type bridge privé `td03-private`.
- **Résolution DNS interne :** L'API contacte la base de données via le nom canonique de service `postgres:5432`, résolu automatiquement par le résolveur DNS interne embarqué de Docker, sans recourir à des adresses IP statiques.
- **Images épinglées par digest immuable :**
  - **API :** `ghcr.io/antoninesilv/containerization/delivery-api@sha256:551f77f7c1fcb94da5f7d382eb9b636cfb1a686bb4e344bfb4b6e8c3f7dc1e03` (issu de la publication du TD02 et tracé dans `release.env`).
  - **PostgreSQL :** `postgres:16-alpine@sha256:1a66d744c1b459e13b05a8fca341da84cb63383e99ce262210efee5a319d4551` (défini par le lock du cours dans `versions.env`).
- **Limites de ressources explicites :**
  - `postgres` : `--memory=512m --cpus=1.0 --pids-limit=100`
  - `delivery-api` : `--memory=256m --cpus=0.5 --pids-limit=50`
  - Politique de redémarrage : `--restart=unless-stopped`
  - Labels de conformité : `--label course.lab=TD03 --label course.environment=course-lab`
- **Sonde de disponibilité `/readyz` :**
  - Interrogée depuis un conteneur éphémère (`curlimages/curl`) connecté sur le même réseau bridge privé `td03-private`.
  - Statut obtenu : `HTTP/1.1 200 OK`, charge utile `{"dependency":"postgres","status":"ready"}` (validé dans `curl_readyz.txt` et `readyz-check.txt`), confirmant la liaison effective entre l'API et PostgreSQL.

## 2. Non-exposition hôte et gestion des secrets
- **Absence stricte d'exposition sur l'hôte :**
  - L'inspection `docker inspect --format '{{json .HostConfig.PortBindings}}'` confirme qu'aucun port n'est publié sur l'hôte :
    - `postgres` : `{"5432/tcp":null}` (confirmé par `ports_postgres.txt` et `postgres-ports.json`).
    - `delivery-api` : `{"8000/tcp":null}` (confirmé par `ports_api.txt` et `api-ports.json`).
  - Les deux services sont strictement inaccessibles depuis l'extérieur de la machine hôte et du réseau privé.
- **Gestion sécurisée du mot de passe (File Secret) :**
  - Le mot de passe fort est stocké dans un fichier au sein du volume nommé `td03-postgres-secret`.
  - Ce volume est monté en lecture seule (`:ro`) dans les deux conteneurs sur `/run/secrets/db_password.txt`.
  - L'application et la base exploitent la variable `POSTGRES_PASSWORD_FILE=/run/secrets/db_password.txt`.
  - Aucun secret ne transite en clair par des variables d'environnement directes (`POSTGRES_PASSWORD`), par l'historique shell ou par les dépôts Git (`secrets/` exclu dans `.gitignore` et `.dockerignore`).

## 3. Preuve et raisonnement sur la persistance des données
- **Insertion de marqueurs synthétiques :**
  - Un élément synthétique a été créé via l'API REST : `POST /api/items` avec le nom `"api-synthetic-item"`.
  - L'API a retourné l'identifiant généré : `{"id":34,"name":"api-synthetic-item","created_at":"Fri, 02 Oct 2026 11:46:06 GMT"}` (tracé dans `active-api-records.json`).
  - L'enregistrement direct SQL correspondant a été extrait de la base : `34|api-synthetic-item` (tracé dans `active-db-record.txt` et `db_insert_initial.txt`).
- **Épreuve de destruction et remplacement de conteneurs :**
  - Les deux conteneurs ont été arrêtés et supprimés de manière forcée : `docker rm -f postgres delivery-api`.
  - La pile a été relancée à partir de `scripts/td03-run.sh`, instanciant de nouveaux conteneurs avec de **nouveaux Container IDs**.
  - Après redémarrage et attente de disponibilité, la requête API `GET /api/items/34` et la requête SQL dans la table `items` ont renvoyé exactement les mêmes données (ID `34` et nom `"api-synthetic-item"`).
- **Justification technique :**
  - Un simple redémarrage (`docker restart`) préserve la couche inscriptible éphémère du conteneur (`writable container layer`), ce qui masquerait un stockage erroné dans le conteneur lui-même.
  - La destruction complète (`docker rm`) détruit irréversiblement cette couche inscriptible. Le fait que les données soient conservées et réaccessibles avec de nouveaux Container IDs démontre formellement que l'état réside dans le volume persistant nommé `td03-postgres-data` (`/var/lib/postgresql/data`).

## 4. Sauvegarde, validation d'intégrité et reprise sur cible jetable
- **Création et vérification de l'archive de sauvegarde :**
  - Dump généré à chaud via `pg_dump` au format binaire personnalisé (`-F c`, compressé gzip) dans `backups/td03.dump`.
  - Taille non nulle vérifiée : `test -s backups/td03.dump`.
  - Empreinte cryptographique calculée et consignée :  
    `4bf712af7e5537e1ff8e99868dea94596271efcbba7f954364d6a628fa8ac9f5  backups/td03.dump` (tracée dans `backup-checksum.txt`).
  - Inspection de la structure interne (TOC) via `pg_restore --list` : 11 entrées validées, comprenant la table `public.items`, la séquence `items_id_seq` et la contrainte de clé primaire `items_pkey` (tracée dans `backup-toc.txt`).
- **Test de reprise sur cible isolée et jetable :**
  - Déploiement d'un conteneur dédié `postgres-restore` utilisant un volume temporaire jetable `td03-postgres-restore-data`.
  - Isolation réseau absolue : `--network none` (aucun accès réseau, aucun port exposé) afin de garantir qu'aucune requête extérieure ou conflit ne vienne perturber le test.
  - Restauration de l'archive via `pg_restore`.
  - Contrôle des données restaurées : L'enregistrement ID `34` (`api-synthetic-item`) a été extrait et validé identique à l'enregistrement d'origine.
  - Mesure temporelle : L'opération de restauration complète s'est exécutée en **0,84 seconde**.
  - Non-régression de la production : Durant toute la durée du test, le conteneur de production `postgres` est resté en ligne, disponible et inchangé (`accepting connections`, cf. `postgres-status.txt`).
  - Nettoyage sécurisé : Suppression immédiate du conteneur jetable `postgres-restore` et de son volume temporaire après validation.

## 5. Périmètre et limites d'exploitation de la sauvegarde
- **Portée réelle :** Cette sauvegarde logique garantit la restaurabilité de l'état figé à l'instant précis du dump (`2026-10-02 12:25:16 UTC`).
- **Limites d'exploitation :**
  - **RPO > 0 :** En l'absence de réplication continue ou d'archivage des journaux de transactions (WAL - Write-Ahead Logs) pour un Point-In-Time Recovery (PITR), toutes les transactions intervenant après le dump sont perdues en cas de sinistre.
  - **Périmètre machine :** L'archive résidant localement sur l'hôte, elle ne protège pas contre une perte physique du serveur ou du disque hôte. Un véritable plan de reprise d'activité (PRA / Disaster Recovery) exige la réplication externe et chiffrée de cette archive vers un stockage objet hors-site.

## 6. Synthèse et transition vers le TD04
- Tous les critères d'évaluation du TD03 sont satisfaits et attestés par des traces d'exécution dans `evidence/TD03/`.
- Les secrets et les archives brutes restent exclus du suivi de version Git.
- L'infrastructure est prête pour le **TD04**, où ces services privés (API + base) seront intégrés dans une architecture orchestrée avec **Docker Compose** derrière un reverse proxy **Nginx**.