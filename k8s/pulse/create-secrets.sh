#!/usr/bin/env bash
# Creates or rotates the lab-pulse webhook Secret (used by lab-pulse and lab-digest).
# Idempotent: safe to re-run. The URL is read without echo and never stored in the repo.
set -euo pipefail
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse
read -rsp "lab-pulse Discord webhook URL: " URL; echo
kubectl -n pulse create secret generic lab-pulse \
  --from-literal=url="$URL" --dry-run=client -o yaml | kubectl apply -f -