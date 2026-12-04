#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
kubectl apply -k .
kubectl -n sandbox rollout status deployment/web --timeout=180s
kubectl -n sandbox get pods,svc -o wide