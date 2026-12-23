#!/usr/bin/env bash
# Lets the CI identity assign roles anywhere in the lab subscription, except the three roles that
# can hand out access themselves: Owner, User Access Administrator and Role Based Access Control
# Administrator (ADR 0007, which replaces the narrow grant from ADR 0005).
#
# Run by a human who is Owner on the subscription. CI cannot run this for itself, on purpose.
# Run from Git Bash. Safe to re-run: it skips the grant if one already exists on the subscription.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash on Windows rewrites arguments that start with "/" (scopes)

ROLE="Role Based Access Control Administrator"
clean() { tr -d '\r'; }     # the Windows az prints CRLF line endings

SUB=$(az account show --query id -o tsv | clean)
SUB_NAME=$(az account show --query name -o tsv | clean)
APP_ID=$(gh variable get AZURE_CLIENT_ID | clean)
SP_OID=$(az ad sp show --id "$APP_ID" --query id -o tsv | clean)
SCOPE="/subscriptions/$SUB"
OLD_SCOPE="$SCOPE/resourceGroups/rg-lab-core-net"

# Look the role GUIDs up instead of typing them from memory.
guid() { az role definition list --name "$1" --query "[0].name" -o tsv | clean; }
OWNER=$(guid "Owner")
UAA=$(guid "User Access Administrator")
RBACA=$(guid "$ROLE")
for g in "$SP_OID" "$OWNER" "$UAA" "$RBACA"; do
  [[ "$g" =~ ^[0-9a-fA-F-]{36}$ ]] || { echo "A lookup failed (got '$g'). Nothing changed." >&2; exit 1; }
done

echo "Subscription: $SUB_NAME"
echo "CI may assign every role except: Owner, User Access Administrator, $ROLE"
read -r -p "Type yes to continue: " answer
[ "$answer" = "yes" ] || { echo "Stopped. Nothing changed."; exit 1; }

# Write and delete both need a condition, or one of them stays unrestricted.
BLOCKED="{$OWNER, $UAA, $RBACA}"
COND="((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR (@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAllValues:GuidNotEquals $BLOCKED)) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR (@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAllValues:GuidNotEquals $BLOCKED))"

grants() {  # ids of this role held by CI at exactly the given scope
  az role assignment list --assignee "$SP_OID" --role "$ROLE" --scope "$1" \
    --query "[?scope=='$1'].id" -o tsv | clean
}

if [ -n "$(grants "$SCOPE")" ]; then
  echo "CI already holds this role on the subscription, so the grant was skipped. Check its condition below."
else
  az role assignment create \
    --assignee-object-id "$SP_OID" \
    --assignee-principal-type ServicePrincipal \
    --role "$ROLE" \
    --scope "$SCOPE" \
    --condition "$COND" \
    --condition-version "2.0" -o none
  echo "Wide grant created."
fi

# Remove the old narrow grant last, so CI is never without one.
OLD_ID=$(grants "$OLD_SCOPE")
if [ -n "$OLD_ID" ]; then
  az role assignment delete --ids "$OLD_ID"
  echo "Old grant on rg-lab-core-net removed."
fi

echo "CI role assignments now:"
az role assignment list --assignee "$SP_OID" --all \
  --query "[].{role:roleDefinitionName, scope:scope, condition:condition!=null}" -o table
