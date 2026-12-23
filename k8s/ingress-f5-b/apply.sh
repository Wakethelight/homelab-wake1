#!/usr/bin/env bash
# The second F5 controller: own namespace, own class, own namespace label, own NodePorts.
set -euo pipefail
cd "$(dirname "$0")"

CHART_VERSION="2.9.1"   # keep in step with k8s/ingress-f5/apply.sh

kubectl apply -k .

helm upgrade --install f5-ingress-b oci://ghcr.io/nginx/charts/nginx-ingress \
  --version "${CHART_VERSION}" \
  --namespace nginx-ingress-b \
  -f values.yaml \
  --skip-crds \
  --wait --timeout 3m

kubectl -n f5-demo-b rollout status deploy/web --timeout=120s
kubectl get ingressclass
