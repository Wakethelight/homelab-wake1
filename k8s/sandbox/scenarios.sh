#!/usr/bin/env bash
# Sandbox scenario engine. Usage: scenarios.sh run | check | reveal | reset
# Everything it touches is in the sandbox namespace. It never prints the picked scenario.
set -euo pipefail

NS=sandbox
WANT=2
SVC_URL="http://web.sandbox.svc.cluster.local/healthz"
URL="${URL:-}"
DRY="${DRY:-0}"

SCENARIOS=(bad-image bad-selector bad-targetport bad-readiness oom-limit missing-configmap deny-all-netpol scaled-to-zero)

post() { # post <title> <description> <color>
  local payload
  payload=$(jq -nc --arg t "$1" --arg d "$2" --argjson c "$3" '{embeds: [{title: $t, description: $d, color: $c}]}')
  if [ "$DRY" = "1" ] || [ -z "$URL" ]; then
    echo "NOT POSTED: $1 - $2"
    return 0
  fi
  curl -fsS -m 10 -H "Content-Type: application/json" -d "$payload" "$URL" >/dev/null || echo "warning: Discord post failed" >&2
}

ensure_state() {
  kubectl -n "$NS" create configmap scenario-state \
    --from-literal=active= --from-literal=last= --from-literal=started=0 --from-literal=okcount=0 >/dev/null 2>&1 || true
}
state_get() { kubectl -n "$NS" get configmap scenario-state -o "jsonpath={.data.$1}" 2>/dev/null || true; }
state_set() {
  kubectl -n "$NS" patch configmap scenario-state --type merge \
    -p "$(jq -nc --arg k "$1" --arg v "$2" '{data: {($k): $v}}')" >/dev/null
}

symptom() {
  case "$1" in
    bad-image)         echo "web in sandbox: a rollout looks stuck. Users still get answers, but it never finishes." ;;
    bad-selector)      echo "web in sandbox: the pods look fine, but requests to the Service fail." ;;
    bad-targetport)    echo "web in sandbox: pods are Ready, but the Service refuses connections." ;;
    bad-readiness)     echo "web in sandbox: a new version is rolling out but never becomes ready." ;;
    oom-limit)         echo "web in sandbox: new pods keep restarting." ;;
    missing-configmap) echo "web in sandbox: new pods are stuck starting up." ;;
    deny-all-netpol)   echo "web in sandbox: everything shows Running and Ready, but requests time out." ;;
    scaled-to-zero)    echo "web in sandbox: nothing is serving." ;;
  esac
}

cause() {
  case "$1" in
    bad-image)         echo "Image changed to a tag that does not exist. New pod: ErrImagePull, then ImagePullBackOff; old pods keep serving. Look at: get pods, describe pod (Events), rollout status. Fix: rollout undo or set the image back." ;;
    bad-selector)      echo "The Service selector no longer matches the pod labels, so it has no endpoints. Look at: get endpointslices, describe svc, get pods --show-labels. Fix: correct the selector." ;;
    bad-targetport)    echo "The Service targetPort points at a port nothing listens on. Look at: describe svc, the pod containerPort. Fix: targetPort back to http." ;;
    bad-readiness)     echo "The readiness probe path was changed to one that returns 404, so new pods never become Ready. Look at: describe pod (Events), rollout status. Fix: probe path back to /healthz." ;;
    oom-limit)         echo "The memory limit was cut to 16Mi, so the container is OOMKilled and CrashLoopBackOff. Look at: describe pod (Last State), get pods. Fix: restore requests and limits." ;;
    missing-configmap) echo "The pod template mounts a ConfigMap that does not exist. New pods stay ContainerCreating with FailedMount. Look at: describe pod (Events), get configmaps. Fix: volume back to web-config." ;;
    deny-all-netpol)   echo "A deny-all ingress NetworkPolicy selects the web pods. Everything looks healthy but traffic times out. Look at: get networkpolicy, describe networkpolicy. Fix: delete the policy." ;;
    scaled-to-zero)    echo "The Deployment was scaled to 0 replicas. Look at: get deploy, get pods. Fix: scale back to 2." ;;
  esac
}

inject() {
  case "$1" in
    bad-image)
      kubectl -n "$NS" set image deployment/web web=ghcr.io/wakethelight/lab-api:9.9.9 ;;
    bad-selector)
      kubectl -n "$NS" patch service web --type merge -p '{"spec":{"selector":{"app":"web-v2"}}}' ;;
    bad-targetport)
      kubectl -n "$NS" patch service web --type json -p '[{"op":"replace","path":"/spec/ports/0/targetPort","value":9090}]' ;;
    bad-readiness)
      kubectl -n "$NS" patch deployment web --type json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/nope"}]' ;;
    oom-limit)
      kubectl -n "$NS" patch deployment web --type json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/resources/requests/memory","value":"8Mi"},{"op":"replace","path":"/spec/template/spec/containers/0/resources/limits/memory","value":"16Mi"}]' ;;
    missing-configmap)
      kubectl -n "$NS" patch deployment web --type json -p '[{"op":"replace","path":"/spec/template/spec/volumes/0/configMap/name","value":"web-config-v2"}]' ;;
    deny-all-netpol)
kubectl -n "$NS" apply -f - <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny
  namespace: sandbox
  labels:
    scenario: "true"
spec:
  podSelector:
    matchLabels:
      app: web
  policyTypes:
    - Ingress
EOF
      ;;
    scaled-to-zero)
      kubectl -n "$NS" scale deployment web --replicas=0 ;;
  esac
}

healthy() {
  local ready updated avail total gen obs
  ready=$(kubectl -n "$NS" get deployment web -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true)
  updated=$(kubectl -n "$NS" get deployment web -o jsonpath='{.status.updatedReplicas}' 2>/dev/null || true)
  avail=$(kubectl -n "$NS" get deployment web -o jsonpath='{.status.availableReplicas}' 2>/dev/null || true)
  total=$(kubectl -n "$NS" get deployment web -o jsonpath='{.status.replicas}' 2>/dev/null || true)
  gen=$(kubectl -n "$NS" get deployment web -o jsonpath='{.metadata.generation}' 2>/dev/null || true)
  obs=$(kubectl -n "$NS" get deployment web -o jsonpath='{.status.observedGeneration}' 2>/dev/null || true)
  [ "${ready:-0}" = "$WANT" ] && [ "${updated:-0}" = "$WANT" ] && [ "${avail:-0}" = "$WANT" ] \
    && [ "${total:-0}" = "$WANT" ] && [ "${gen:-1}" = "${obs:-0}" ] || return 1
  curl -fsS -m 5 "$SVC_URL" >/dev/null 2>&1
}

reset_app() {
  kubectl -n "$NS" delete networkpolicy -l scenario=true --ignore-not-found >/dev/null
  kubectl apply -f /baseline/app.yaml >/dev/null
  kubectl -n "$NS" rollout status deployment/web --timeout=150s >/dev/null
}

cmd_run() {
  ensure_state
  if [ -n "$(state_get active)" ]; then
    post "Scenario already active" "Fix the current one, or run reset." 16705372
    return 0
  fi
  if ! healthy; then
    echo "baseline unhealthy, resetting first"
    reset_app
  fi
  local last pick i broken=0
  last=$(state_get last)
  while :; do
    pick=${SCENARIOS[$((RANDOM % ${#SCENARIOS[@]}))]}
    [ "$pick" != "$last" ] && break
  done
  if ! inject "$pick" >/dev/null 2>&1; then
    echo "inject command failed"
  fi
  for i in $(seq 1 18); do
    sleep 5
    if ! healthy; then
      broken=1
      break
    fi
  done
  state_set last "$pick"
  if [ "$broken" = "0" ]; then
    reset_app
    post "Scenario had no effect" "The sandbox never broke, so nothing is active. Run again." 9807270
    return 0
  fi
  state_set okcount 0
  state_set started "$(date +%s)"
  state_set active "$pick"
  post "Sandbox scenario started" "$(symptom "$pick")" 15105570
}

cmd_check() {
  ensure_state
  local active ok started mins
  active=$(state_get active)
  if [ -z "$active" ]; then
    return 0
  fi
  if healthy; then
    ok=$(( $(state_get okcount) + 1 ))
    if [ "$ok" -ge 2 ]; then
      started=$(state_get started)
      mins=$(( ($(date +%s) - started) / 60 ))
      state_set active ""
      state_set okcount 0
      post "Sandbox fixed" "Healthy again after about ${mins} min. What it was: $(cause "$active")" 5763719
    else
      state_set okcount "$ok"
    fi
  else
    state_set okcount 0
  fi
}

cmd_reveal() {
  local active
  active=$(state_get active)
  if [ -z "$active" ]; then
    post "Nothing to reveal" "No scenario is active." 9807270
    return 0
  fi
  post "Scenario reveal" "$(cause "$active")" 3447003
}

cmd_reset() {
  ensure_state
  reset_app
  state_set active ""
  state_set okcount 0
  post "Sandbox reset" "Back to the baseline. Run again for a new scenario." 5763719
}

case "${1:-}" in
  run)    cmd_run ;;
  check)  cmd_check ;;
  reveal) cmd_reveal ;;
  reset)  cmd_reset ;;
  *) echo "usage: scenarios.sh run|check|reveal|reset" >&2; exit 2 ;;
esac