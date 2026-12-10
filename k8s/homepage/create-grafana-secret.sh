#!/usr/bin/env bash
# Stores the Grafana widget login for Homepage (keys: user, password) in namespace homepage.
# Use the low-privilege "homepage" Grafana user, never admin. Input is read without echo.
set -euo pipefail

read -rp "Grafana widget username [homepage]: " U; U="${U:-homepage}"
read -rsp "Grafana widget password: " P; echo
[ -n "$P" ] || { echo "Empty password. Nothing changed." >&2; exit 1; }

kubectl -n homepage create secret generic homepage-grafana \
  --from-literal=user="$U" \
  --from-literal=password="$P" \
  --dry-run=client -o yaml | kubectl apply -f -
echo "Stored Secret homepage-grafana in namespace homepage."