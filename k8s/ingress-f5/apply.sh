#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

CHART_VERSION="2.9.1"

kubectl apply -k .

helm upgrade --install f5-ingress oci://ghcr.io/nginx/charts/nginx-ingress \
  --version "${CHART_VERSION}" \
  --namespace nginx-ingress \
  -f values.yaml \
  --skip-crds \
  --wait --timeout 3m

kubectl -n nginx-ingress get pods,svc
kubectl get ingressclass