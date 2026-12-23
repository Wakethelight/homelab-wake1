#!/usr/bin/env bash
# Sets who may use the ops console. Replaces the whole list.
set -euo pipefail
kubectl get ns ops >/dev/null 2>&1 || { echo "Run k8s/ops/apply.sh first." >&2; exit 1; }
read -rp "Allowed Tailscale logins, comma separated: " USERS
USERS="${USERS//[[:space:]]/}"
if [ -z "$USERS" ]; then echo "Nothing entered. Nothing changed." >&2; exit 1; fi
kubectl -n ops create secret generic ops-allowed-users --from-literal="users=${USERS}" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n ops rollout restart deploy/ops-api   # the pod reads the list only when it starts
kubectl -n ops rollout status deploy/ops-api --timeout=120s