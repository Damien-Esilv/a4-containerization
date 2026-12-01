# Observations TD02 - Construction et Publication Sécurisée

## 1. Comportement du Cache Docker
- **Build 1 (`build-first.txt`) :** Exécution complète de chaque étape (téléchargement de base, compilation pip avec vérification des hashes sha256).
- **Build 2 (`build-second.txt`) :** Toutes les étapes réutilisent le cache Docker (`CACHED`), validant la stabilité des couches et l'ordonnancement optimal du Dockerfile.

## 2. Vérification des Sondes HTTP
- `/healthz` : Statut 200 OK (Gunicorn et l'application répondent).
- `/readyz` : Statut 503 / Service Unavailable (comportement attendu : PostgreSQL est absent avant le TD03).
- `/version` : Retourne le SHA Git attendu : `<VOTRE_RELEASE_SHA>`.

## 3. Conformité de l'Image et Sécurité
- Utilisateur d'exécution : `10001:10001` (confirmé par `docker inspect`).
- Port exposé : `8000/tcp`.
- Forme Exec : Gunicorn s'exécute en PID 1 et capture directement `SIGTERM`.

## 4. Statut de Publication Registre (GHCR)
<!-- Choisissez la section A ou la section B selon votre résultat -->

### Option A - Succès
- Référence immuable enregistrée : `ghcr.io/<owner>/<repo>/delivery-api@sha256:<digest>`
- Alignement de révision : Le conteneur exécuté via son digest distant renvoie le même Git SHA `<VOTRE_RELEASE_SHA>` sur `/version`.

### Option B - Porte Bloquée (Gate BLOCKED)
- Statut : **BLOCKED**
- Motif : Échec d'authentification ou de permissions lors du `docker push` vers GHCR.
- Erreur observée (expurgée de jeton/secret) : `denied: installation not allowed to Create organization package`
- Action conservatoire : Tests validés localement, `release.env` non généré avec un faux digest.