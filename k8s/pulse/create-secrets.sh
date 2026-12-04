#!/usr/bin/env bash
# Creates or rotates the Kuma push-monitor Secret "kuma-push" in the pulse namespace.
# One key per job: wow_weekly, wow_nudge, lab_pulse, lab_digest. Idempotent: safe to re-run.
# For each job, paste the Push URL Kuma shows on that monitor's page, or press Enter to keep
# the stored value (or to skip a job that has no monitor yet). Only the token is kept: the host
# is rewritten to the in-cluster Service, so DNS (lab.internal) and Traefik are not in the path.
set -euo pipefail
NS=pulse
SECRET=kuma-push
JOBS=(wow_weekly wow_nudge lab_pulse lab_digest)
BASE="http://uptime-kuma.kuma.svc.cluster.local:3001/api/push"

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"

ARGS=()
for job in "${JOBS[@]}"; do
  EXISTING=$(kubectl -n "$NS" get secret "$SECRET" -o "jsonpath={.data.${job}}" 2>/dev/null | base64 -d 2>/dev/null || true)
  # One-time migration: seed wow_weekly from the old single-purpose Secret.
  if [ -z "$EXISTING" ] && [ "$job" = "wow_weekly" ]; then
    EXISTING=$(kubectl -n "$NS" get secret wow-kuma-push -o jsonpath='{.data.url}' 2>/dev/null | base64 -d 2>/dev/null || true)
  fi
  read -rsp "Kuma push URL for ${job} (Enter keeps stored / skips): " URL; echo
  URL="${URL//[[:space:]]/}"
  if [ -z "$URL" ]; then
    if [ -n "$EXISTING" ]; then
      ARGS+=(--from-literal="${job}=${EXISTING}")
      echo "  ${job}: kept stored value."
    else
      echo "  ${job}: skipped."
    fi
    continue
  fi
  case "$URL" in
    */api/push/*) ;;
    *) echo "  ${job}: expected a URL containing /api/push/<token>. Nothing changed." >&2; exit 1 ;;
  esac
  TOKEN="${URL#*/api/push/}"
  TOKEN="${TOKEN%%\?*}"
  TOKEN="${TOKEN%%/*}"
  if [ -z "$TOKEN" ]; then
    echo "  ${job}: no token found in that URL. Nothing changed." >&2
    exit 1
  fi
  ARGS+=(--from-literal="${job}=${BASE}/${TOKEN}")
  echo "  ${job}: stored (token not shown)."
done

if [ "${#ARGS[@]}" -eq 0 ]; then
  echo "No values to store. Nothing changed." >&2
  exit 1
fi
kubectl -n "$NS" create secret generic "$SECRET" "${ARGS[@]}" --dry-run=client -o yaml | kubectl apply -f -
echo "Stored in Secret ${SECRET} (values not shown)."