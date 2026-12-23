#!/usr/bin/env bash
# Run the agent once. Usage: bash k8s/triage/run.sh evidence | print | post
set -euo pipefail
MODE="${1:-}"
case "$MODE" in
  evidence|print|post) ;;
  *) echo "usage: run.sh evidence|print|post" >&2; exit 2 ;;
esac
JOB="triage-${MODE}-$(date +%s)"
if [ "$MODE" = post ]; then
  # post is already the CronJob's default. "kubectl set env" prints nothing when nothing changes.
  kubectl -n triage create job "$JOB" --from=cronjob/triage >/dev/null
else
  kubectl -n triage create job "$JOB" --from=cronjob/triage --dry-run=client -o yaml \
    | kubectl set env --local -f - "MODE=${MODE}" -o yaml \
    | kubectl create -f - >/dev/null
fi

for _ in $(seq 1 100); do
  DONE=$(kubectl -n triage get job "$JOB" -o jsonpath='{.status.conditions[?(@.status=="True")].type}')
  case "$DONE" in *Complete*|*Failed*) break ;; esac
  sleep 2
done
kubectl -n triage logs "job/$JOB"
case "${DONE:-}" in *Complete*) ;; *) echo "Job $JOB did not complete: ${DONE:-still running}" >&2; exit 1 ;; esac
