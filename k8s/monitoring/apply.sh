#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. The Grafana admin Secret is separate (create-secrets.sh).
set -euo pipefail
cd "$(dirname "$0")"

PROM_CHART_VERSION="31.1.0"      # appVersion v3.16.0, from helm show chart on 2026-12-10
GRAFANA_CHART_VERSION="15.0.0"   # appVersion 13.4.0, from helm show chart on 2026-12-10

kubectl apply -k .
kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1 \
  || { echo "Secret grafana-admin is missing. Run ./create-secrets.sh first." >&2; exit 1; }

helm upgrade --install prometheus oci://ghcr.io/prometheus-community/charts/prometheus \
  --version "${PROM_CHART_VERSION}" \
  --namespace monitoring \
  -f prometheus-values.yaml \
  --wait --timeout 5m

helm upgrade --install grafana oci://ghcr.io/grafana-community/helm-charts/grafana \
  --version "${GRAFANA_CHART_VERSION}" \
  --namespace monitoring \
  -f grafana-values.yaml \
  --wait --timeout 5m

kubectl -n monitoring get pods,svc,pvc,ingress -o wide