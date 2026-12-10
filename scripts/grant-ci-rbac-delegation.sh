#!/usr/bin/env bash
# One-time grant, run by a human who can assign roles (Owner or User Access Administrator).
# Gives the CI identity "Role Based Access Control Administrator" on rg-lab-core-net, limited by an
# ABAC condition to two roles: Network Contributor and Private DNS Zone Contributor (ADR 0005).
# Run from Git Bash. Safe to re-run only if you first delete the old assignment.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash on Windows rewrites arguments that start with "/" (scopes)

SUB=$(az account show --query id -o tsv)
APP_ID=$(gh variable get AZURE_CLIENT_ID)
SP_OID=$(az ad sp show --id "$APP_ID" --query id -o tsv)

# Look the role GUIDs up instead of typing them from memory.
NETC=$(az role definition list --name "Network Contributor" --query "[0].name" -o tsv)
DNSC=$(az role definition list --name "Private DNS Zone Contributor" --query "[0].name" -o tsv)
[ -n "$NETC" ] && [ -n "$DNSC" ] || { echo "Role lookup failed." >&2; exit 1; }
echo "Network Contributor=$NETC  Private DNS Zone Contributor=$DNSC"

SCOPE="/subscriptions/$SUB/resourceGroups/rg-lab-core-net"

# Write and delete both need a condition, or one of them stays unrestricted.
COND="( (!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$NETC, $DNSC}) ) AND ( (!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$NETC, $DNSC}) )"

az role assignment create \
  --assignee-object-id "$SP_OID" \
  --assignee-principal-type ServicePrincipal \
  --role "Role Based Access Control Administrator" \
  --scope "$SCOPE" \
  --condition "$COND" \
  --condition-version "2.0"
