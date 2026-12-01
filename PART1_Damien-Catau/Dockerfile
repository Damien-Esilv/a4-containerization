# syntax=docker/dockerfile:1.7

# Frozen by the semester version manifest. Students may override this build
# argument only with another instructor-approved digest.
ARG PYTHON_IMAGE=python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b

# 1. ÉTAPE BUILDER (Installation sécurisée)
FROM ${PYTHON_IMAGE} AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1
WORKDIR /build
COPY requirements.txt ./


RUN pip install --no-cache-dir --prefix=/install --require-hashes -r requirements.txt


# 2. ÉTAPE RUNTIME (Image finale minimale)
FROM ${PYTHON_IMAGE} AS runtime

# Déclaration des arguments de build requis pour les labels OCI
ARG APP_VERSION="1.0.0"
ARG GIT_SHA="unknown"
ARG SOURCE_URL="https://github.com/Damien-Esilv/a4-containerization"

# Ajout des labels standard OCI (Open Container Initiative)
LABEL org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.source="${SOURCE_URL}"

ENV APP_VERSION="${APP_VERSION}" \
    GIT_SHA="${GIT_SHA}"

# Sécurité : Création d'un utilisateur et groupe non-privilégié (UID/GID 10001)
RUN groupadd -g 10001 appgroup && \
    useradd -u 10001 -g appgroup -m -s /bin/bash appuser

WORKDIR /app

# Copie des dépendances compilées depuis l'étape builder
COPY --from=builder /install /usr/local

# Copie exclusive des fichiers de l'application nécessaires à l'exécution
COPY --chown=10001:10001 wsgi.py ./
COPY --chown=10001:10001 app/ ./app/

# Passage à l'utilisateur non-privilégié
USER 10001:10001

# Exposition du port de l'API
EXPOSE 8000

# Documentation du signal d'arrêt (SIGTERM par défaut pour Gunicorn)
STOPSIGNAL SIGTERM

# Sonde de vitalité (Healthcheck) bornée avec curl
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/healthz').read()" || exit 1

# Démarrage de Gunicorn en mode Exec-form (PID 1)
ENTRYPOINT ["gunicorn", "--bind", "0.0.0.0:8000", "wsgi:application"]





# STUDENT-TASK(TD02): install the hash-locked dependencies into an artifact
# that can be copied into a minimal runtime stage. Do not copy application
# source before this dependency step.

# STUDENT-TASK(TD02): add a separate runtime stage that:
# - consumes the same locked PYTHON_IMAGE argument;
# - accepts APP_VERSION, GIT_SHA and SOURCE_URL build arguments;
# - records OCI version, source and full Git revision labels;
# - copies only the dependency artifact and required application files;
# - creates and selects UID/GID 10001;
# - exposes port 8000 and documents SIGTERM behavior;
# - starts Gunicorn as the exec-form PID 1 command;
# - implements a bounded liveness health check.

# This builder-only scaffold is intentionally not a runnable submission.
