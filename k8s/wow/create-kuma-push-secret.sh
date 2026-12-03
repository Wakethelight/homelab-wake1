#!/usr/bin/env bash
# Creates or rotates the Kuma push-monitor Secret for wow-weekly. Idempotent: safe to re-run.
# Paste the Push URL that Kuma shows on the monitor page. Only the token is kept: the host is
# rewritten to the in-cluster Service, so DNS (lab.internal) and Traefik are not in the path.
# Separate from create-secrets.sh so you never have to re-type the Discord webhook.
set -euo pipefail
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse
read -rsp "Kuma push URL (from the monitor page): " URL; echo
URL="${URL//[[:space:]]/}"
case "$URL" in
  */api/push/*) ;;
  *) echo "Expected a URL containing /api/push/<token>. Nothing changed." >&2; exit 1 ;;
esac
TOKEN="${URL#*/api/push/}"
TOKEN="${TOKEN%%\?*}"
TOKEN="${TOKEN%%/*}"
if [ -z "$TOKEN" ]; then
  echo "No token found in that URL. Nothing changed." >&2
  exit 1
fi
kubectl -n pulse create secret generic wow-kuma-push \
  --from-literal=url="http://uptime-kuma.kuma.svc.cluster.local:3001/api/push/${TOKEN}" \
  --dry-run=client -o yaml | kubectl apply -f -
echo "Stored (token not shown)."