#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. The Secret is separate (create-secrets.sh).
set -euo pipefail
cd "$(dirname "$0")"
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse
if ! kubectl -n pulse get secret healthchecks-ping >/dev/null 2>&1; then
  echo "Secret pulse/healthchecks-ping not found. Run ./create-secrets.sh first." >&2
  exit 1
fi
kubectl apply -f healthchecks-ping.yaml
kubectl -n pulse get cronjob healthchecks-ping