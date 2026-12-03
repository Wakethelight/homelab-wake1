#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
kubectl -n pulse create configmap lab-wow-script --from-file=wow.sh --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f wow.yaml
kubectl -n pulse get cronjob