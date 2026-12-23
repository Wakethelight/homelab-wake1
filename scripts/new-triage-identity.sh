#!/usr/bin/env bash
# One-time, run by a person on the PC in Git Bash. Creates the Entra identity for the triage agent
# on the Pi cluster and lets it call models on one Foundry account, nothing else.
# Run it again to rotate: it adds a new secret and leaves the old one working until you remove it.
# PowerShell twin: new-triage-identity.ps1. Change both together.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash rewrites arguments that start with "/" (scopes)

NAME=sp-lab-triage
FOUNDRY="${FOUNDRY:-aif-ephwake-lab1}"
RG=rg-lab-core-platform
END_DATE="${END_DATE:-2027-03-31}"

SCOPE=$(az cognitiveservices account show -g "$RG" -n "$FOUNDRY" --query id -o tsv | tr -d '\r')
[ -n "$SCOPE" ] || { echo "Foundry account $FOUNDRY not found. Apply lab-core first." >&2; exit 1; }

APP_ID=$(az ad app list --filter "displayName eq '$NAME'" --query "[0].appId" -o tsv | tr -d '\r')
if [ -z "$APP_ID" ]; then
  APP_ID=$(az ad app create --display-name "$NAME" --query appId -o tsv | tr -d '\r')
  echo "Created app $NAME"
fi
SP_OID=$(az ad sp show --id "$APP_ID" --query id -o tsv 2>/dev/null | tr -d '\r' || true)
if [ -z "$SP_OID" ]; then
  SP_OID=$(az ad sp create --id "$APP_ID" --query id -o tsv | tr -d '\r')
  sleep 15   # a new principal takes a moment to be visible everywhere
fi

az role assignment create --assignee-object-id "$SP_OID" --assignee-principal-type ServicePrincipal \
  --role "Cognitive Services OpenAI User" --scope "$SCOPE" --output none

SECRET=$(az ad app credential reset --id "$APP_ID" --append --display-name pi-cluster \
  --end-date "$END_DATE" --query password -o tsv 2>/dev/null | tr -d '\r')

echo
echo "Put these in Bitwarden now (item: sp-lab-triage). The secret is shown once."
echo "  tenant:   $(az account show --query tenantId -o tsv | tr -d '\r')"
echo "  client:   $APP_ID"
echo "  secret:   $SECRET"
echo "  endpoint: https://$FOUNDRY.openai.azure.com"
echo "  expires:  $END_DATE"
