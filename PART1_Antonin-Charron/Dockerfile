# syntax=docker/dockerfile:1.7

# Frozen by the semester version manifest. Students may override this build
# argument only with another instructor-approved digest.
ARG PYTHON_IMAGE=python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b

# --- Stage 1: Builder ---
FROM ${PYTHON_IMAGE} AS builder

ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1

WORKDIR /build

COPY requirements.txt ./

# Install hash-locked dependencies into an isolated directory prefix
RUN pip install --no-deps --require-hashes --prefix=/install -r requirements.txt

# --- Stage 2: Runtime ---
FROM ${PYTHON_IMAGE} AS runtime

ARG APP_VERSION="unknown"
ARG GIT_SHA="unknown"
ARG SOURCE_URL="unknown"

# OCI labels
LABEL org.opencontainers.image.title="API Application" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.source="${SOURCE_URL}"

# Variables d'environnement pour Python ET pour propager les ARG à l'application
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/app/bin:${PATH}" \
    PYTHONPATH="/opt/app/lib/python3.12/site-packages:${PYTHONPATH}" \
    APP_VERSION="${APP_VERSION}" \
    GIT_SHA="${GIT_SHA}" \
    SOURCE_URL="${SOURCE_URL}"

WORKDIR /app

# Création de l'utilisateur non privilégié
RUN groupadd -g 10001 appgroup && \
    useradd -u 10001 -g appgroup -s /sbin/nologin -M appuser

# Copie des artefacts de dépendances depuis le builder
COPY --from=builder --chown=10001:10001 /install /opt/app

# Copie du code applicatif
COPY --chown=10001:10001 wsgi.py ./
COPY --chown=10001:10001 app/ ./app/

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["python", "-c", "import urllib.request, sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2).getcode() == 200 else 1)"]

USER 10001:10001

CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "2", "wsgi:application"]