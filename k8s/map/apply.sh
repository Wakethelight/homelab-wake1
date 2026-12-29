#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. No secrets needed.
set -euo pipefail
cd "$(dirname "$0")"
bash ../lab-api-image/guard.sh map "$@"
kubectl apply -k .
kubectl -n map rollout status deploy/map-api --timeout=180s
kubectl -n map get pod,svc