#!/usr/bin/env bash
set -euo pipefail
read -rsp "WoW Discord webhook URL: " URL; echo
kubectl -n pulse create secret generic wow-webhook \
  --from-literal=url="$URL" --dry-run=client -o yaml | kubectl apply -f -