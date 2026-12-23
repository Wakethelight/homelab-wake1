#!/usr/bin/env bash
# Creates or rotates the Secret triage-agent. Enter keeps a stored value. Nothing is printed.
set -euo pipefail
NS=triage
SECRET=triage-agent
KEYS=(AZURE_TENANT_ID AZURE_CLIENT_ID AZURE_CLIENT_SECRET MODEL_ENDPOINT URL)

ask_for() {
  case "$1" in
    AZURE_TENANT_ID)     echo "Tenant ID" ;;
    AZURE_CLIENT_ID)     echo "Client ID of sp-lab-triage" ;;
    AZURE_CLIENT_SECRET) echo "Client secret of sp-lab-triage" ;;
    MODEL_ENDPOINT)      echo "Model endpoint (https://<name>.openai.azure.com)" ;;
    URL)                 echo "Discord webhook URL" ;;
  esac
}

kubectl get ns "$NS" >/dev/null 2>&1 || { echo "Run k8s/triage/apply.sh first." >&2; exit 1; }

ARGS=()
for key in "${KEYS[@]}"; do
  OLD=$(kubectl -n "$NS" get secret "$SECRET" -o "jsonpath={.data.${key}}" 2>/dev/null | base64 -d 2>/dev/null || true)
  read -rsp "$(ask_for "$key") (Enter keeps the stored one): " NEW; echo
  NEW="${NEW//[[:space:]]/}"
  VALUE="${NEW:-$OLD}"
  if [ -z "$VALUE" ]; then echo "  $key: no value given and none stored. Nothing changed." >&2; exit 1; fi
  case "$key" in
    MODEL_ENDPOINT) [[ "$VALUE" == https://*.openai.azure.com* ]] || { echo "  $key: expected https://<name>.openai.azure.com. Nothing changed." >&2; exit 1; } ;;
    URL) [[ "$VALUE" == https://discord*.com/api/webhooks/* ]] || { echo "  $key: not a Discord webhook URL. Nothing changed." >&2; exit 1; } ;;
  esac
  ARGS+=(--from-literal="${key}=${VALUE}")
done

kubectl -n "$NS" create secret generic "$SECRET" "${ARGS[@]}" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
echo "Stored in Secret ${SECRET} (values not shown)."
