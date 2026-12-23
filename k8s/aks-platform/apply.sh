#!/usr/bin/env bash
# Run on the PC in Git Bash, logged in to az. Fills in secret-demo.yaml and applies it to the
# private cluster through "az aks command invoke". The IDs stay out of the repo.
# PowerShell twin: apply.ps1. Change both together.
set -euo pipefail
cd "$(dirname "$0")"
VAULT="${VAULT:-kv-ephwake-lab1}"
RG=rg-lab-eph-compute
AKS=aks-lab-eph

CLIENT_ID=$(az identity show -g rg-lab-core-platform -n id-aks-vault-reader --query clientId -o tsv | tr -d '\r')
TENANT_ID=$(az account show --query tenantId -o tsv | tr -d '\r')
[ -n "$CLIENT_ID" ] && [ -n "$TENANT_ID" ] || { echo "Could not read the IDs from Azure." >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
sed -e "s/__CLIENT_ID__/$CLIENT_ID/g" -e "s/__TENANT_ID__/$TENANT_ID/g" -e "s/__VAULT__/$VAULT/g" \
  secret-demo.yaml > "$TMP/secret-demo.yaml"
cd "$TMP"
az aks command invoke -g "$RG" -n "$AKS" --file secret-demo.yaml \
  --command "kubectl apply -f secret-demo.yaml && kubectl -n platform rollout status deploy/secret-demo --timeout=50s"
