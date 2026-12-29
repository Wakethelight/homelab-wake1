#!/usr/bin/env bash
# Stops a plain redeploy from changing the lab-api version. Each app's apply.sh calls it
# from its own folder: bash ../lab-api-image/guard.sh <namespace> [--release]
set -euo pipefail
NS="$1"
FLAG="${2:-}"
IMAGE="ghcr.io/wakethelight/lab-api"
case "$FLAG" in
  ""|--release) ;;
  *) echo "usage: apply.sh [--release]" >&2; exit 2 ;;
esac

# Keep only the lab-api images, once each, on one line. No match is fine.
lab_api_only() { grep -o "${IMAGE}[^ \"]*" | sort -u | paste -sd' ' - || true; }

rendered=$(kubectl kustomize .)
live=$(kubectl -n "$NS" get deploy,cronjob -o jsonpath='{..image}')
wanted=$(lab_api_only <<<"$rendered")
running=$(lab_api_only <<<"$live")

if [ -z "$running" ]; then
  echo "$NS: first install, $wanted"
elif [ "$running" = "$wanted" ]; then
  echo "$NS: no version change, $wanted"
elif [ "$FLAG" = "--release" ]; then
  echo "$NS: releasing $running -> $wanted"
else
  echo "STOPPED, nothing was applied. This would change the lab-api version in $NS:" >&2
  echo "  running: $running" >&2
  echo "  in git:  $wanted" >&2
  echo "If you mean it, run the same command with --release." >&2
  exit 1
fi