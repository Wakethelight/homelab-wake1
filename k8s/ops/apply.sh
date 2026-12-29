#!/usr/bin/env bash
# Idempotent. Needs the namespaces it writes Roles into.
set -euo pipefail
cd "$(dirname "$0")"
kubectl get ns homepage kuma sandbox >/dev/null
bash ../lab-api-image/guard.sh ops "$@"
kubectl apply -k .
kubectl -n ops rollout status deploy/ops-api --timeout=180s
kubectl -n ops get pod,svc,ingress,networkpolicy
kubectl -n ops get secret ops-allowed-users >/dev/null 2>&1 \
  || echo "Note: no allowed users yet, so everyone gets a 403. Next: bash k8s/ops/set-allowed-users.sh"