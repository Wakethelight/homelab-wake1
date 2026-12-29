FROM python:3.13.13-slim-trixie

LABEL org.opencontainers.image.source="https://github.com/Wakethelight/homelab-wake1"
LABEL org.opencontainers.image.description="Lab API: read-only cluster status JSON and the daily Discord digest"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_ROOT_USER_ACTION=ignore

WORKDIR /srv

# Dependencies first so this layer is cached until requirements.txt changes.
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY app ./app

# Numeric UID so Kubernetes can verify runAsNonRoot.
RUN useradd --system --uid 10001 --no-create-home labapi
USER 10001

# Set by the workflow from k8s/lab-api-image. Last, so a new version keeps the cached layers.
ARG VERSION=dev
ENV LAB_API_VERSION=$VERSION

EXPOSE 8080
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080"]
