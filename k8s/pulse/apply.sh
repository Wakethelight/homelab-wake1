#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. Secrets are separate (create-secrets.sh).
set -euo pipefail
cd "$(dirname "$0")"
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse
kubectl apply -f configmaps.yaml -f digest-rbac.yaml -f lab-pulse.yaml -f lab-api.yaml -f digest.yaml
# The digest script used to live in a ConfigMap. The Python image replaced it.
kubectl -n pulse delete configmap lab-digest-script --ignore-not-found
kubectl -n pulse rollout status deploy/lab-api --timeout=180s
kubectl -n pulse get cronjob,deploy,svc
