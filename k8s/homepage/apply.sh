#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
kubectl apply -k .
kubectl -n homepage rollout restart deploy/homepage
kubectl -n homepage rollout status deploy/homepage --timeout=300s
kubectl -n homepage get pod,ingress -o wide