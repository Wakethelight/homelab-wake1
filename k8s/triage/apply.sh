#!/usr/bin/env bash
# Idempotent. Needs the sandbox namespace to exist (k8s/sandbox/apply.sh).
set -euo pipefail
cd "$(dirname "$0")"
kubectl get ns sandbox >/dev/null
bash ../lab-api-image/guard.sh triage "$@"
kubectl apply -k .
kubectl -n triage get cronjob
kubectl -n triage get secret triage-agent >/dev/null 2>&1 \
  || echo "Note: no triage-agent Secret yet. MODE=evidence works without it. For the rest: bash k8s/triage/create-secrets.sh"
