#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. Secrets are separate (create-secrets.sh).
set -euo pipefail
cd "$(dirname "$0")"
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse
kubectl -n pulse create configmap lab-digest-script --from-file=digest.sh --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f configmaps.yaml -f digest-rbac.yaml -f lab-pulse.yaml -f digest.yaml
kubectl -n pulse get cronjob