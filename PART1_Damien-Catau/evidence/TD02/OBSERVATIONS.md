# Step 1 — Complete the image definition · 30 minutes

Cette étape clé du laboratoire TD02 s'est concentrée sur la création d'un `Dockerfile` de production professionnel, répondant aux exigences strictes de sécurité, de traçabilité et de reproductibilité :

* **Build Multi-Étapes (*Multi-Stage*)** : Séparation nette entre l'environnement de construction (`builder`) et l'environnement minimal de production (`runtime`) pour alléger l'image finale.
* **Sécurité de la Chaîne d'Approvisionnement** : Utilisation d'une image de base figée par son empreinte cryptographique SHA-256 et installation des paquets Python avec vérification stricte des hashes (`--require-hashes`).
* **Principe du Moindre Privilège** : Création et sélection d'un utilisateur non-privilégié (`UID/GID 10001`) pour exécuter l'application en toute sécurité.
* **Standards OCI et Supervision** :
* Intégration de métadonnées normalisées (version, commit Git, source).
* Implémentation d'une sonde de vitalité (*health check*) bornée sur le point de terminaison `/healthz`.
* Démarrage de Gunicorn en mode *Exec-form* (PID 1) garantissant une transmission correcte du signal d'arrêt `SIGTERM`.


* **Collecte des Preuves** : Lancement de la construction de l'image avec injection dynamique du commit Git et redirection des flux vers le fichier de preuve `evidence/TD02/docker-build.txt`.



C'est une excellente décision d'ignorer ce script s'il n'est pas requis par les consignes principales. Concentrons-nous sur ce que tu as brillamment accompli et testé jusqu'ici.

Voici un résumé clair et structuré des tests et des validations que tu viens de réaliser pour le **TD02** :

# Step 2 — Build twice and inspect source identity · 35 minutes

* **Initialisation et Versioning Git** :
* Création du dépôt Git local, premier commit de l'ensemble du projet de starter et liaison avec le dépôt distant sur GitHub (`a4-containerization`).


* Suivi rigoureux de la révision grâce à l'intégration du SHA du commit Git.


* **Construction Sécurisée et Multi-Étapes (*Multi-stage Build*)** :
* Utilisation d'un `Dockerfile` séparant la phase de compilation/installation (`builder`) de l'environnement final de production (`runtime`).
* Emploi d'une image de base Python verrouillée par son empreinte cryptographique SHA-256 (`python:3.12-slim@sha256:...`) pour garantir une reproductibilité totale.
* Installation des dépendances avec vérification stricte des hashes (`--require-hashes`) via le fichier `requirements.txt` généré par `pip-compile`.


* **Respect des Standards de Sécurité et OCI** :
* Application du principe du moindre privilège : l'image finale s'exécute sous un utilisateur et un groupe dédiés non-privilégiés (**`UID/GID 10001`**).
* Intégration de métadonnées normalisées (labels OCI) incluant la version (`0.2.0`), la révision Git complète et l'URL source du projet.
* Implémentation d'une sonde de vitalité (*health check*) et démarrage de Gunicorn en mode *Exec-form* (PID 1) pour une gestion propre des signaux d'arrêt (`SIGTERM`).


* **Analyse du Comportement du Cache Docker** :
* Réalisation d'un double build successif (`build-first.txt` et `build-second.txt`).
* Le deuxième build a démontré l'efficacité du système de cache de Docker avec des étapes entièrement réutilisées (`CACHED`), prouvant l'optimisation de l'ordre des instructions dans le `Dockerfile`.


* **Inspection des Métadonnées** :
* Validation par la commande `docker image inspect` que l'utilisateur configuré et les labels OCI sont correctement intégrés dans l'image finale.



# Step 3 — Run the candidate and test its HTTP contract · 30 minutes

L'objectif de cette étape était d'exécuter le conteneur `td02-api` et d'en vérifier les endpoints HTTP sur le port hôte **8080** mapped vers le port **8000** du conteneur.

#### Problèmes rencontrés et corrections

1. **Erreur d'architecture / image non trouvée** : L'option `--platform linux/amd64` forçait un téléchagement d'image à la place de l'image construite localement.
* **Solution** : Suppression du paramètre `--platform` pour l'exécution sur architecture native Apple Silicon (`arm64`).


2. **Permission deniée (`PermissionError: [Errno 13]`)** : L'utilisateur non-privilégié `10001` n'avait pas les droits de lecture sur `/app/wsgi.py`.
* **Solution** : Ajout du flag `--chown=10001:10001` lors de la copie des fichiers dans le `Dockerfile`.


3. **Module manquant (`ModuleNotFoundError: No module named 'app'`)** : Le package applicatif n'était pas transféré dans le stage `runtime`.
* **Solution** : Ajout de la directive `COPY --chown=10001:10001 app/ ./app/` dans le `Dockerfile`.



#### Résultats des requêtes `curl`

* `GET /healthz` $\rightarrow$ **200 OK** (`{"application":"delivery-api","status":"ok"}`) : la liveness probe fonctionne.
* `GET /version` $\rightarrow$ **200 OK** : renvoie les métadonnées de version de l'image.
* `GET /readyz` $\rightarrow$ Échec (non-2xx) : comportement attendu en l'absence de base de données PostgreSQL à ce stade.