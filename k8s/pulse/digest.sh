#!/bin/sh
set -eu
NODES=$(kubectl get nodes --no-headers)
READY=$(echo "$NODES" | awk '$2=="Ready"{n++} END{print n+0}')
LINES=$(echo "$NODES" | awk '{printf "%s  %s\n", $1, $2}')
BAD=$(kubectl get pods -A --no-headers | awk '$4!="Running" && $4!="Completed"{n++} END{print n+0}')
MSG=$(printf 'Lab digest: %s of %s nodes Ready\n%s\nPods not Running: %s\nDashboard: %s' "$READY" "$EXPECTED" "$LINES" "$BAD" "$DASHBOARD_URL")
jq -n --arg c "$MSG" '{content:$c}' | curl -fsS -m 10 -H "Content-Type: application/json" -d @- "$URL"
