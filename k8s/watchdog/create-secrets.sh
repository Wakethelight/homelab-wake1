#!/usr/bin/env bash
# Creates or rotates the Healthchecks.io ping URL Secret. Idempotent: safe to re-run.
# The ping URL is a bearer secret: anyone who has it can send "alive" pings for you.
# It is read without echo and goes straight into a Kubernetes Secret, never to disk or git.
set -euo pipefail
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse
read -rsp "Healthchecks.io ping URL (https://hc-ping.com/...): " URL; echo
URL="${URL//[[:space:]]/}"
case "$URL" in
  https://*/*) ;;
  *) echo "That does not look like an https:// ping URL. Nothing changed." >&2; exit 1 ;;
esac
kubectl -n pulse create secret generic healthchecks-ping \
  --from-literal=url="$URL" --dry-run=client -o yaml | kubectl apply -f -
HOST="${URL#https://}"
HOST="${HOST%%/*}"
echo "Stored. Host: ${HOST} (path not shown)"