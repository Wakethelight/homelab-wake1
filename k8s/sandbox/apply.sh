#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
kubectl apply -k .
kubectl -n sandbox rollout status deployment/web --timeout=180s
kubectl -n sandbox get cronjob
kubectl -n sandbox get secret scenario-webhook >/dev/null 2>&1 || echo "Note: no scenario-webhook Secret yet. Run: bash k8s/sandbox/create-secrets.sh"