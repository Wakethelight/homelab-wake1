#!/usr/bin/env bash
# Creates or rotates the Grafana admin Secret (keys: admin-user, admin-password).
# The password is read without echo and goes straight into a Kubernetes Secret, never to disk or git.
# Store the same password in Bitwarden (item: grafana-admin).
# NOTE: Grafana only reads this on first start. Changing the Secret later does NOT change the password
# in an existing grafana.db. To rotate: kubectl -n monitoring exec deploy/grafana -- grafana cli admin reset-admin-password '<new>'
set -euo pipefail
cd "$(dirname "$0")"

kubectl apply -f namespace.yaml

read -rsp "Grafana admin password (12+ chars): " PW; echo
read -rsp "Repeat it: " PW2; echo
[ "$PW" = "$PW2" ] || { echo "Passwords differ. Nothing changed." >&2; exit 1; }
[ "${#PW}" -ge 12 ] || { echo "Shorter than 12 characters. Nothing changed." >&2; exit 1; }

kubectl -n monitoring create secret generic grafana-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="$PW" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "Stored Secret grafana-admin in namespace monitoring."