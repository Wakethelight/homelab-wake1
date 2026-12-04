#!/usr/bin/env bash
# Creates or rotates the Discord webhook Secret for the sandbox scenario engine. Idempotent.
# Enter keeps the stored value. The URL is never printed.
set -euo pipefail
kubectl get ns sandbox >/dev/null 2>&1 || kubectl create ns sandbox
EXISTING=$(kubectl -n sandbox get secret scenario-webhook -o jsonpath='{.data.url}' 2>/dev/null | base64 -d 2>/dev/null || true)
read -rsp "Discord webhook URL (Enter keeps the stored one): " URL; echo
URL="${URL//[[:space:]]/}"
if [ -z "$URL" ]; then
  if [ -n "$EXISTING" ]; then
    echo "Kept stored value."
    exit 0
  fi
  echo "No URL given and none stored. Nothing changed." >&2
  exit 1
fi
case "$URL" in
  https://discord.com/api/webhooks/*|https://discordapp.com/api/webhooks/*) ;;
  *) echo "That does not look like a Discord webhook URL. Nothing changed." >&2; exit 1 ;;
esac
kubectl -n sandbox create secret generic scenario-webhook --from-literal=url="$URL" --dry-run=client -o yaml | kubectl apply -f -
echo "Stored (URL not shown)."