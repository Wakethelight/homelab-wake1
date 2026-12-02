#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. Secrets are separate (create-secrets.sh).
set -euo pipefail
cd "$(dirname "$0")"
kubectl -n kuma apply -f kuma.yaml
kubectl -n kuma rollout status deploy/uptime-kuma --timeout=900s
kubectl -n kuma get pod,pvc,svc -o wide