#!/usr/bin/env bash
# Creates or rotates the Healthchecks.io ping URLs Secret (keys: url, kuma_url).
# Idempotent: safe to re-run. At each prompt, press Enter to keep the value already stored.
# Ping URLs are bearer secrets: anyone who has one can send "alive" pings for you.
# They are read without echo and go straight into a Kubernetes Secret, never to disk or git.
set -euo pipefail
kubectl get ns pulse >/dev/null 2>&1 || kubectl create ns pulse

current() {   # print the stored value of key $1, or nothing if there is none
  kubectl -n pulse get secret healthchecks-ping -o "jsonpath={.data.$1}" 2>/dev/null \
    | base64 -d 2>/dev/null || true
}

ask() {       # $1 = prompt, $2 = key name; sets the global ANSWER
  local v
  read -rsp "$1 (Enter keeps the current value): " v; echo
  v="${v//[[:space:]]/}"
  [ -n "$v" ] || v="$(current "$2")"
  case "$v" in
    https://*/*) ANSWER="$v" ;;
    *) echo "No valid https:// ping URL for '$2'. Nothing changed." >&2; exit 1 ;;
  esac
}

ask "Cluster check ping URL (https://hc-ping.com/...)" url;      CLUSTER_URL="$ANSWER"
ask "Kuma check ping URL    (https://hc-ping.com/...)" kuma_url; KUMA_URL="$ANSWER"

kubectl -n pulse create secret generic healthchecks-ping \
  --from-literal=url="$CLUSTER_URL" \
  --from-literal=kuma_url="$KUMA_URL" \
  --dry-run=client -o yaml | kubectl apply -f -

host() { local h="${1#https://}"; echo "${h%%/*}"; }
echo "Stored. cluster host: $(host "$CLUSTER_URL"), kuma host: $(host "$KUMA_URL") (paths not shown)"