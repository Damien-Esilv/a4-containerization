# syntax=docker/dockerfile:1.7

ARG PYTHON_IMAGE=python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b

# 1. Builder stage: install hash-locked dependencies into an isolated prefix
FROM ${PYTHON_IMAGE} AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1
WORKDIR /build
COPY requirements.txt ./
RUN pip install --no-cache-dir --prefix=/install --require-hashes -r requirements.txt

# 2. Runtime stage: minimal non-root image
FROM ${PYTHON_IMAGE} AS runtime

ARG APP_VERSION="1.0.0"
ARG GIT_SHA="unknown"
ARG SOURCE_URL="https://github.com/Damien-Esilv/a4-containerization"

LABEL org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.source="${SOURCE_URL}"

ENV APP_VERSION="${APP_VERSION}" \
    GIT_SHA="${GIT_SHA}"

RUN groupadd -g 10001 appgroup && \
    useradd -u 10001 -g appgroup -m -s /bin/bash appuser

WORKDIR /app

COPY --from=builder /install /usr/local
COPY --chown=10001:10001 wsgi.py gunicorn.conf.py ./
COPY --chown=10001:10001 app/ ./app/

USER 10001:10001

EXPOSE 8000

STOPSIGNAL SIGTERM

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz').read()" || exit 1

ENTRYPOINT ["gunicorn", "-c", "gunicorn.conf.py", "wsgi:application"]
