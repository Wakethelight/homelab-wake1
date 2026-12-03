#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
CHART_VERSION="0.46.0"    # from: helm search repo headlamp/headlamp --versions | head

kubectl apply -k .
helm repo add headlamp https://kubernetes-sigs.github.io/headlamp/ >/dev/null 2>&1 || true
helm repo update headlamp
helm upgrade --install headlamp headlamp/headlamp \
  --namespace headlamp \
  --version "$CHART_VERSION" \
  -f values.yaml \
  --wait
kubectl -n headlamp get pods,svc,ingress