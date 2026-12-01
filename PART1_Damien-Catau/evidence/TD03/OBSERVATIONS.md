# TD03 — Runtime Contracts, Private Networking and Recoverable Data

## Step 1 — Prepare private resources and a file secret
- Création du réseau bridge privé `td03-private` et des deux volumes nommés `td03-postgres-data` et `td03-postgres-secret` avec les labels `course.lab=TD03` et `course.environment=course-lab`.
- **Gestion et sécurité du mot de passe :** le mot de passe aléatoire est stocké dans le fichier `pg_password` à l'intérieur du volume Docker dédié `td03-postgres-secret` (donc jamais commité dans Git ni inclus dans une image Docker). Ses permissions sont fixées à `0444` afin qu'il soit lisible uniquement en lecture seule par PostgreSQL (`UID 999`) et par l'API (`UID 10001`), sans possibilité de modification depuis les conteneurs.

## Step 2 — Connect PostgreSQL and the API privately
- Script reproductible : [`scripts/td03-run.sh`](../../scripts/td03-run.sh) (avec initialisation SQL via `db/init/001-schema.sql`, limites CPU/RAM).
- **Séparation des accès (réseau vs volume) :**
  - Le conteneur `delivery-api` **ne monte jamais le volume de données `td03-postgres-data`** : il n'a pas besoin de connaître ce volume ni de toucher aux fichiers sur disque. Il communique uniquement avec PostgreSQL via le réseau privé `td03-private` en résolvant le nom DNS interne `postgres:5432`.
  - Seul le conteneur `postgres` monte `td03-postgres-data` sur `/var/lib/postgresql/data` pour lire et modifier les fichiers de la base de données.
  - Les deux conteneurs montent en revanche `td03-postgres-secret` en lecture seule (`:ro`) sur `/run/secrets` et reçoivent le **chemin du fichier** (`POSTGRES_PASSWORD_FILE=/run/secrets/pg_password`) au lieu du mot de passe en clair dans une variable d'environnement : le secret n'apparaît ainsi ni dans `docker inspect`, ni dans les logs.
- Aucun port publié sur l'hôte (`Ports: {}` vérifié dans [`ports-inspect.txt`](ports-inspect.txt)).
- Sondage interne sur le réseau privé `td03-private` : `GET http://delivery-api:8000/readyz` retourne `{"dependency":"postgres","status":"ready"}` ([`readyz.txt`](readyz.txt)).

## Step 3 — Prove data survives container replacement
- Insertion d'un item via l'API (`POST /api/items` → `{"id":1,"name":"td03-api-item"}`) et d'une ligne marqueur dans PostgreSQL (`lab_marker` → `(1, 'TD03-PERSIST')`).
- IDs des conteneurs **avant** suppression :
  - `/postgres` : `2eee9d021696f68fe4ae903e9944ffef5abbc69cf3b33416730e7ce0499020f6`
  - `/delivery-api` : `3d8daab877d6afd1e0b4968f726e84a3df699abd7bc32566633fad7d18a9cfe2`
- Après `docker stop` + `docker rm` des deux conteneurs et relance via `./scripts/td03-run.sh`, les IDs ont changé (**nouveaux conteneurs**) :
  - `/postgres` : `a00c36c6a7f3a819e2f877c0be83b8e83870055caeefb50558012488c19a1fc0`
  - `/delivery-api` : `ef892d5d25099fe744855f3166dbb93d63e0e07e243655682c8039aa0f84b184`
- Les données (`td03-api-item` et `TD03-PERSIST`) sont toujours présentes parce que `scripts/td03-run.sh` rebranche le nouveau conteneur `postgres` sur le même volume nommé `td03-postgres-data` (tandis que `delivery-api` retrouve `postgres` via le DNS du réseau `td03-private`).

## Step 4 — Make and test a backup on disposable data
- Exécution de [`scripts/backup.sh`](../../scripts/backup.sh) → export SQL dans [`backup.sql`](backup.sql) (`2.6K`).
- Suppression des conteneurs **et** destruction du volume `td03-postgres-data` (`docker volume rm td03-postgres-data`), puis recréation d'un volume vide et relance via `./scripts/td03-run.sh` (nouveaux IDs : `fe17238d...` et `8a8f48e6...`).
- Vérification avant restauration : `items` vide (`0 rows`), `lab_marker` inexistante.
- Exécution de [`scripts/restore.sh`](../../scripts/restore.sh) → restauration complète vérifiée dans [`restore-check.txt`](restore-check.txt) (`td03-api-item` et `TD03-PERSIST` retrouvés).

## Step 5 — Three distinct claims
1. **Isolation réseau et découverte de services :** `delivery-api` joint `postgres:5432` via le DNS interne du réseau privé `td03-private`, sans aucun port exposé sur la machine hôte (`Ports: {}`) et sans accès direct au volume de la base.
2. **Persistance par volume nommé :** le remplacement des conteneurs (`docker rm` + `td03-run.sh`, prouvé par le changement d'IDs) ne détruit pas les données car seul `postgres` monte le volume nommé `td03-postgres-data` sur `/var/lib/postgresql/data`. Un simple `docker restart` garderait le même ID de conteneur et ne prouverait pas la survie à la suppression.
3. **Récupération par sauvegarde logique :** un volume nommé protège contre la perte du conteneur, mais pas contre la perte ou corruption du volume lui-même (`docker volume rm`, erreur SQL). Le cycle `backup.sh` (`pg_dump`) → `restore.sh` (`psql`) prouve qu'on peut reconstruire la base à partir d'un volume vierge.




1. **L'API (`delivery-api`), c'est TON application :** Ce n'est pas un intermédiaire externe entre ton app et PostgreSQL, c'est ton propre programme (ton backend) qui tourne dans son conteneur.
* **Comment elle parle à PostgreSQL ?** Par le **réseau** (via le protocole SQL sur `postgres:5432`). Elle n'a donc **aucun besoin** du volume de données (`td03-postgres-data`).
* **Pourquoi `postgres` a besoin du nom du volume (`td03-postgres-data`) ?** Uniquement pour savoir sur quel "disque dur externe" enregistrer les données de manière permanente, afin qu'elles ne disparaissent pas si le conteneur `postgres` est supprimé ou recréé.



---

### Comment le mot de passe est-il géré et pourquoi est-ce sécurisé ?

Dans ton TD03, le mot de passe est géré en 3 temps pour ne **jamais** apparaître en clair dans ton code ou dans tes logs :

1. **Où est-il stocké ?**
Il est stocké dans un **second volume Docker à part**, appelé **`td03-postgres-secret`**, à l'intérieur d'un simple fichier texte nommé **`pg_password`**.
*(Il n'est donc ni dans ton code Git, ni dans ton dossier VS Code, ni dans le volume des données `td03-postgres-data`).*
2. **Comment les deux conteneurs le récupèrent-ils ?**
Au lancement, ton script branche ce volume `td03-postgres-secret` en **lecture seule (`:ro`)** sur les deux conteneurs (`postgres` et `delivery-api`). Chacun va simplement lire le contenu du fichier `pg_password` au moment où il démarre.
3. **Qu'est-ce qui rend cette méthode sécurisée ?**
* **Pas de mot de passe dans le code ou l'image :** Si tu partages ton `Dockerfile` ou ton code sur GitHub, personne ne voit ton mot de passe.
* **Pas de mot de passe dans les variables d'environnement :** Si on passait le mot de passe en clair dans une commande (`-e POSTGRES_PASSWORD=1234`), n'importe qui faisant un `docker inspect` ou regardant l'historique du terminal pourrait le lire. Avec un fichier dans un volume, il reste invisible.
* **Lecture seule (`:ro`) et droits stricts (`0400` / `0440`) :** Les conteneurs ont uniquement le droit de *lire* le fichier (pas de le modifier ou de le supprimer), et grâce aux permissions Linux (`chmod`), seuls les utilisateurs autorisés dans les conteneurs peuvent ouvrir ce fichier.