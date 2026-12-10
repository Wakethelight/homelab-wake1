# Week 4 Thursday (2026-12-10): CI runs lab-core and lab-eph, then Prometheus + Grafana

Time: 1.5 hours. Part A is 25 minutes and has one deadline (tonight's nightly destroy). Part B is the build. Work through it at your own pace.

## What I read before writing this

- `CLAUDE-CONTEXT.md`, the three Terraform workflows, `lab-ephemeral/main.tf`, `data.tf`, `variables.tf`, the `k8s/` conventions (ingress-f5, headlamp, kuma, watchdog) and `pi/gateway/lab.conf`.
- Chart versions come from your output: Prometheus chart **31.1.0** (app v3.16.0), Grafana chart **15.0.0** (app 13.4.0).
- I could not reach ghcr.io from my side, so I have not seen the 31.1.0 and 15.0.0 values files. Part B step 2 checks every key I use against the real values before you apply. The RBAC condition syntax in Part A is written from the documented pattern, not re-fetched this session (the Learn page would not load). `az` rejects a malformed condition at create time, so a mistake is loud.

---

# Part A: let the runner do lab-core and lab-eph

## What is actually in the way

lab-core is already fine. It applies on merge, and everything in `aks-network.tf` (subnet, NSG, private DNS zone, links) is something Contributor can create. Nothing to change there.

lab-eph has three problems, in this order of urgency:

| # | Problem | Effect | Fix |
|---|---|---|---|
| 1 | CI is Contributor. Contributor cannot write or delete role assignments (`Microsoft.Authorization/*`). `main.tf` has two (`aks_subnet`, `aks_dns_zone`). | CI apply AND CI destroy fail at the role assignments. | Delegate role assignment to CI with a condition (A1). |
| 2 | `aks_admin_group_object_id` has no default and no workflow sets `TF_VAR_aks_admin_group_object_id`. | Once the AKS code is on main, every plan fails with "No value for required variable": PR checks, the dispatch button, and the nightly `plan -destroy`. | Repo variable plus one env line in three workflows (A2, A3). |
| 3 | A private AKS API is not reachable from GitHub-hosted runners. | Terraform is fine (it only talks to ARM). `kubectl` and `helm` against `aks-lab-eph` from Actions will not work. | Not solved here. See "What this does not do". |

## Read this before you merge anything

Your AKS code is staged but not on main. Two consequences:

- **Tonight's nightly destroy runs main's code against the shared state.** Terraform destroys orphans in state too, so it will try to delete the cluster, the identity and the two role assignments. The cluster goes first, then the role assignments fail with `AuthorizationFailed` unless A1 is done. The job goes red, the sweep is skipped (it only runs after a successful destroy), and `rg-lab-eph-compute` is left holding the identity. The nightly runs at 04:23 UTC, which is 23:23 tonight.
- **Do not merge a PR to main that touches `terraform/**` or `terraform.yml` without `aks-network.tf` in it.** `terraform.yml` auto-applies lab-core on push to main. Main's lab-core code has no AKS subnet, NSG or DNS zone, so that apply would plan to delete them (the subnet delete would fail while the cluster is in it, but the zone and links could go, and the cluster would lose name resolution). The three workflow edits in A3 therefore ride in the same PR as the AKS code (your Friday PR). Editing only the dispatch and nightly files does not trigger `terraform.yml`, but there is no reason to split them.

## A1. Delegate role assignment to CI, narrowly (do this today)

Decision: CI gets **Role Based Access Control Administrator**, scoped to `rg-lab-core-net` only, with a condition that allows it to assign or remove only **Network Contributor** and **Private DNS Zone Contributor**. Both role assignments in `main.tf` target a subnet and a DNS zone that live in `rg-lab-core-net`, so the scope fits exactly. The condition is why this is not "Owner with extra steps": CI cannot hand itself Owner, cannot grant anything else, and cannot touch role assignments outside that resource group.

Why not the other options: ADR 0005 below has the table. Short version: Owner is too wide, and moving the identity and role assignments into lab-core would still need CI to write role assignments on every lab-core apply.

Create `scripts/grant-ci-rbac-delegation.sh` (new file, paste as is). You run it once, with your own account. CI cannot grant this to itself.

```bash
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
```

Run it (Git Bash, from the repo root, signed in with `az login` as yourself and `gh auth status` green):

```bash
bash scripts/grant-ci-rbac-delegation.sh
```

**Predict:** two GUIDs print, then a JSON block with `"roleDefinitionName": "Role Based Access Control Administrator"`, `"conditionVersion": "2.0"`, a non-empty `"condition"`, and a scope ending in `/resourceGroups/rg-lab-core-net`.

**Verify:**

```bash
SP_OID=$(az ad sp show --id "$(gh variable get AZURE_CLIENT_ID)" --query id -o tsv)
az role assignment list --assignee "$SP_OID" --all \
  --query "[].{role:roleDefinitionName, scope:scope, conditional:condition!=null}" -o table
```

**Predict:** four rows. Contributor (subscription), Storage Blob Data Contributor (state account), Resource Policy Contributor (subscription), Role Based Access Control Administrator (`.../resourceGroups/rg-lab-core-net`, conditional `True`). If the Resource Policy Contributor row is missing, that is from Week 2 and not from this change; tell me.

If `az` says the condition is invalid, paste me the error (it contains no secrets). Do not loosen the condition to make it pass.

Role assignments can take a few minutes to propagate. Wait about 5 minutes before the first CI run that depends on it.

## A2. Repo variable for the Entra group (do this now, it changes nothing yet)

The group ID is not a secret, but you keep it out of git. A repo variable on a public repo is not visible to the public.

```bash
gh variable set AKS_ADMIN_GROUP_OBJECT_ID --body "$(az ad group show --group grp-lab-aks-admins --query id -o tsv)"
gh variable list
```

**Predict:** `gh variable list` shows `AKS_ADMIN_GROUP_OBJECT_ID` next to the six from Week 1, `ADMIN_SSH_PUBLIC_KEY`, `BUDGET_ALERT_EMAILS` and (when set) `LAB_KEEP_UNTIL`. The value column shows the GUID, which is fine to look at in your terminal.

## A3. Workflow edits (small changes, for the Friday PR with the AKS code)

Add this one line to the `env:` block in each of the three files:

```yaml
  TF_VAR_aks_admin_group_object_id: ${{ vars.AKS_ADMIN_GROUP_OBJECT_ID }}
```

Where it goes:

- `.github/workflows/terraform.yml`: after the line `TF_VAR_tfstate_storage_account: ...`. Also add `AKS_ADMIN_GROUP_OBJECT_ID` to the "Settings it reads" comment list at the top.
- `.github/workflows/terraform-lab-dispatch.yml`: after the line `TF_VAR_admin_ssh_public_key: ...`.
- `.github/workflows/lab-nightly-cleanup.yml`: after the line `TF_VAR_admin_ssh_public_key: ...`. This one matters most. Without it the nightly `plan -destroy` dies on the missing variable, the sweep never runs, and the AKS nodes bill all night.

Nothing else changes in the workflows. The dispatch already applies only from `main`, the OIDC subject for a `workflow_dispatch` on main is `ref:refs/heads/main` (already trusted), and the shared `terraform-lab` concurrency group already stops the button and the nightly from colliding.

## A4. The flow once this is in place

- Edit `terraform/envs/lab-core` or `lab-ephemeral` on a branch, open a PR. CI plans all three envs (`gh pr checks --watch`).
- Merge. lab-core and guardrails apply automatically. lab-eph does not.
- Actions tab, **terraform-lab-dispatch**, Run workflow on `main`, action `apply`. About 10 minutes with the AKS create.
- Teardown: the nightly, or the same button with `destroy`.

## A5. Prove it (predict, then break it)

1. **Prove the delete path today, in daylight.** When you are done verifying the cluster, do not run `terraform destroy` from your PC. Run **terraform-lab-dispatch** on `main` with `destroy`. **Predict:** plan shows destroy of the cluster, the identity, the two role assignments, the VMs and so on; apply succeeds. This is main's code against shared state, which is exactly what the nightly does, so a green run tonight means the 23:23 job will be green. If it fails on the role assignments, wait 5 more minutes for propagation and re-run. If it still fails, destroy locally and tell me the error text.
2. **Break it on purpose (after the AKS PR merges).** On a throwaway branch add this to `lab-ephemeral/main.tf`, merge, dispatch `apply`, and expect a failure:

   ```hcl
   resource "azurerm_role_assignment" "condition_probe" {
     scope                = data.azurerm_private_dns_zone.aks.id
     role_definition_name = "Reader"
     principal_id         = azurerm_user_assigned_identity.aks.principal_id
   }
   ```

   **Predict:** the plan is green (planning only reads), the apply fails with an `AuthorizationFailed` on `Microsoft.Authorization/roleAssignments/write`, even though the scope is inside `rg-lab-core-net`. The role is not the problem; the condition is. That is the lesson: RBAC Administrator without a condition would have let it through. Delete the resource afterwards.

## What this does not do

- CI is still Contributor on the whole subscription. Splitting a read-only plan identity from an apply identity remains open (the Week 6 spend card starts that).
- GitHub-hosted runners cannot reach the private AKS API. For anything that runs `kubectl` or `helm` against `aks-lab-eph` you need a runner inside the network (a small ephemeral VM in the spoke, billed by the hour), a runner reached over the Week 9 to 10 VPN, or `az aks command invoke`, which goes through ARM. I have not tested the last one against a cluster with local accounts disabled and an Entra admin group, so treat it as an idea to try, not a promise. Prometheus and Grafana are on the Pi cluster, so none of this blocks today.

## New file: `docs/adr/0005-ci-role-assignment-delegation.md`

```markdown
# 0005: Let CI manage the AKS role assignments

- Status: accepted
- Date: 2026-12-10

## Context

The CI identity (GitHub OIDC) is Contributor on the subscription. Contributor cannot write or delete role assignments. lab-ephemeral creates two for the AKS identity: Network Contributor on the AKS subnet and Private DNS Zone Contributor on the private DNS zone, both inside rg-lab-core-net. Until now these were applied from my PC. The goal is that lab-core and lab-ephemeral can be applied and destroyed from GitHub Actions without a local run, including the nightly destroy, which has to delete those role assignments.

## Options

| Option | What it is | Pros | Cons |
|---|---|---|---|
| A | Give CI "Role Based Access Control Administrator" on rg-lab-core-net, with an ABAC condition limiting it to Network Contributor and Private DNS Zone Contributor | Smallest grant that works. CI cannot grant itself Owner or anything else, and cannot touch other scopes. Teaches delegated role assignment, an SC-500 and AZ-305 topic. | Condition syntax is easy to get wrong. A new role in lab-eph outside the list or outside the resource group needs the grant widened on purpose. The grant itself is applied by hand. |
| B | Give CI Owner or User Access Administrator | Nothing ever fails. | CI can grant itself anything. Already rejected in Week 2 notes. |
| C | Move the identity and role assignments into lab-core (permanent, free) and apply them once from my PC | CI never writes role assignments in lab-eph. | lab-core applies in CI on every merge, so any later change to them needs the PC again. The nightly destroy would no longer test the pattern I want to learn. |

## Decision

Option A. Scope is rg-lab-core-net, not the subscription, because both targets live there. The grant is created by scripts/grant-ci-rbac-delegation.sh, run by me once, because CI cannot give itself this role.

## Consequences

- A role assignment on any other scope or role fails in CI with AuthorizationFailed. That is intended. Widen the condition in a new ADR revision, not quietly.
- The condition covers write and delete. Without the delete half, CI could remove any role assignment in the group.
- Verify with: az role assignment list --assignee <CI object id> --all
- Review again when the CI identity is split into plan and apply identities.
```

---

# Part B: Prometheus + Grafana on the Pi cluster

Run on pi-node2 after `git pull`. The week-04 outline stands, with one correction I will explain in step 6: scaling kube-state-metrics to zero does not make `up` go to 0, the target disappears. That is a better lesson than the one the outline predicted.

## Versions (read from the registries 2026-12-10)

| Chart | OCI location | Chart version | App version |
|---|---|---|---|
| prometheus | `oci://ghcr.io/prometheus-community/charts/prometheus` | **31.1.0** | v3.16.0 |
| grafana | `oci://ghcr.io/grafana-community/helm-charts/grafana` | **15.0.0** | 13.4.0 |

Pinned by chart version, which pins the default image tags (each chart's image tag defaults to its appVersion). Standalone charts, not kube-prometheus-stack, as agreed.

## Design in six lines

- Namespace `monitoring`, in YAML. Releases named `prometheus` and `grafana`, so the Services are `prometheus-server` and `grafana`.
- Scrape every 60 s, keep 7 days or 8 GB, whichever comes first, on a 10 Gi PVC (K3s `local-path`, so it lives on that node's SSD).
- Alertmanager and pushgateway off. node-exporter (one per node) and kube-state-metrics on.
- Memory limits only, no CPU limits (CPU limits throttle for no gain on a lightly loaded Pi). Prometheus limit 1 Gi, Grafana 384 Mi.
- Grafana admin password in Secret `grafana-admin`, created by `create-secrets.sh`, never in git or chat. Prometheus provisioned as the default datasource.
- Front door: Traefik Ingress `grafana.lab.internal` plus a dnsmasq host record. Prometheus gets no ingress (no auth in front of it; look at it with a port-forward).

Honest trade-off: `local-path` volumes are pinned to one node. If the node holding Prometheus' PVC dies, the pod stays Pending and the data on it is lost with the disk. Fine for 7 days of lab metrics. Do not treat it as durable. The Week 14 restic backups do not cover it yet.

## Step 1: files (all new, paste as is)

On your PC create the folder `k8s/monitoring/` with these eight files.

`k8s/monitoring/namespace.yaml`

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: monitoring
```

`k8s/monitoring/kustomization.yaml`

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - namespace.yaml
  - grafana-ingress.yaml
```

`k8s/monitoring/grafana-ingress.yaml`

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: grafana
  namespace: monitoring
spec:
  ingressClassName: traefik
  rules:
    - host: grafana.lab.internal
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: grafana
                port:
                  number: 80
```

`k8s/monitoring/prometheus-values.yaml`

```yaml
# prometheus-community/prometheus 31.1.0 (app v3.16.0). Keys checked against `helm show values` in step 2.
alertmanager:
  enabled: false

prometheus-pushgateway:
  enabled: false

kube-state-metrics:
  enabled: true
  resources:
    requests:
      cpu: 20m
      memory: 64Mi
    limits:
      memory: 192Mi

prometheus-node-exporter:
  enabled: true
  resources:
    requests:
      cpu: 20m
      memory: 32Mi
    limits:
      memory: 96Mi

server:
  global:
    scrape_interval: 60s
    evaluation_interval: 60s
  retention: 7d
  retentionSize: 8GB
  persistentVolume:
    enabled: true
    size: 10Gi          # no storageClass set: K3s default (local-path)
  resources:
    requests:
      cpu: 200m
      memory: 512Mi
    limits:
      memory: 1Gi
```

`k8s/monitoring/grafana-values.yaml`

```yaml
# grafana-community/grafana 15.0.0 (app 13.4.0). Keys checked against `helm show values` in step 2.
admin:
  existingSecret: grafana-admin
  userKey: admin-user
  passwordKey: admin-password

persistence:
  enabled: true
  size: 2Gi

resources:
  requests:
    cpu: 50m
    memory: 128Mi
  limits:
    memory: 384Mi

grafana.ini:
  server:
    domain: grafana.lab.internal
    root_url: http://grafana.lab.internal/
  analytics:
    reporting_enabled: false
    check_for_updates: false
  users:
    allow_sign_up: false

datasources:
  datasources.yaml:
    apiVersion: 1
    datasources:
      - name: Prometheus
        type: prometheus
        uid: prometheus
        access: proxy
        url: http://prometheus-server.monitoring.svc.cluster.local
        isDefault: true
```

`k8s/monitoring/create-secrets.sh`

```bash
#!/usr/bin/env bash
# Creates or rotates the Grafana admin Secret (keys: admin-user, admin-password).
# The password is read without echo and goes straight into a Kubernetes Secret, never to disk or git.
# Store the same password in Bitwarden (item: grafana-admin).
# NOTE: Grafana only reads this on first start. Changing the Secret later does NOT change the password
# in an existing grafana.db. To rotate: kubectl -n monitoring exec deploy/grafana -- grafana cli admin reset-admin-password '<new>'
set -euo pipefail
cd "$(dirname "$0")"

kubectl apply -f namespace.yaml

read -rsp "Grafana admin password (12+ chars): " PW; echo
read -rsp "Repeat it: " PW2; echo
[ "$PW" = "$PW2" ] || { echo "Passwords differ. Nothing changed." >&2; exit 1; }
[ "${#PW}" -ge 12 ] || { echo "Shorter than 12 characters. Nothing changed." >&2; exit 1; }

kubectl -n monitoring create secret generic grafana-admin \
  --from-literal=admin-user=admin \
  --from-literal=admin-password="$PW" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "Stored Secret grafana-admin in namespace monitoring."
```

`k8s/monitoring/apply.sh`

```bash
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
```

Add a short `k8s/monitoring/README.md` only if you want one; it is not required.

## Step 2: check my value keys against the real charts (predict, then verify)

Before applying, confirm the keys I used exist in these exact chart versions. On node2 after `git pull`:

```bash
cd ~/homelab-wake1
helm show values oci://ghcr.io/prometheus-community/charts/prometheus --version 31.1.0 > /tmp/prom-values.yaml
helm show values oci://ghcr.io/grafana-community/helm-charts/grafana --version 15.0.0 > /tmp/grafana-values.yaml

grep -nE '^(alertmanager|prometheus-pushgateway|kube-state-metrics|prometheus-node-exporter):|^  (retention|retentionSize):|^  persistentVolume:|^    size:' /tmp/prom-values.yaml | head -20
grep -nE '^(admin|persistence|datasources|grafana.ini|resources):|^  (existingSecret|userKey|passwordKey):' /tmp/grafana-values.yaml | head -20
```

**Predict:** every top-level block above shows up, `retention` and `retentionSize` appear indented under `server:`, and `existingSecret`, `userKey`, `passwordKey` appear under `admin:`. If any key I used is missing or renamed, do not guess. Paste me the surrounding lines (`sed -n '<n>,<n+15>p'`) and I will fix the values file.

Then render without installing, and check the flags that matter:

```bash
helm template prometheus oci://ghcr.io/prometheus-community/charts/prometheus --version 31.1.0 \
  --namespace monitoring -f k8s/monitoring/prometheus-values.yaml \
  | grep -E 'storage.tsdb.retention|scrape_interval|kind: (Deployment|DaemonSet|StatefulSet|PersistentVolumeClaim)'
```

**Predict:** `--storage.tsdb.retention.time=7d`, `--storage.tsdb.retention.size=8GB`, `scrape_interval: 60s`, one DaemonSet (node-exporter), Deployments for the server and kube-state-metrics, and one PersistentVolumeClaim. No alertmanager or pushgateway objects.

## Step 3: secret, dnsmasq record, apply

```bash
cd ~/homelab-wake1/k8s/monitoring
bash ./create-secrets.sh
bash ./apply.sh
```

**Predict:** `create-secrets.sh` ends with "Stored Secret grafana-admin". `apply.sh` takes 1 to 3 minutes (image pulls on arm64), then prints:

- pods: `prometheus-server-...` **2/2** (server plus config reloader), `prometheus-kube-state-metrics-...` 1/1, three `prometheus-prometheus-node-exporter-...` 1/1 (one per node), `grafana-...` 1/1, all Running
- pvc: `prometheus-server` 10Gi Bound, `grafana` 2Gi Bound
- ingress: `grafana` with host `grafana.lab.internal`

If `--wait` times out on `prometheus-server`, run `kubectl -n monitoring describe pod -l app.kubernetes.io/name=prometheus,app.kubernetes.io/component=server` and read the Events (most likely suspects: PVC pending, image pull, or a memory request the node cannot satisfy).

DNS, on pi-gw. Add one line to `pi/gateway/lab.conf` after the `home.lab.internal` record, commit and pull as you did for kuma and home, install it the same way you did before, and restart dnsmasq:

```
host-record=grafana.lab.internal,10.50.0.12
```

**Verify from node2 before you trust DNS:**

```bash
curl -s -o /dev/null -w "%{http_code}\n" -H "Host: grafana.lab.internal" http://10.50.0.12/login
```

**Predict:** `200`. Then from your PC: `nslookup grafana.lab.internal` returns `10.50.0.12`, and `http://grafana.lab.internal` shows the Grafana login.

## Step 4: every target should be up

On node2:

```bash
kubectl -n monitoring port-forward svc/prometheus-server 9090:80 >/dev/null 2>&1 &
PF=$!
sleep 3
curl -s localhost:9090/api/v1/targets \
  | jq -r '.data.activeTargets[] | [.labels.job, .labels.instance, .health] | @tsv' | sort
kill "$PF"
```

If `jq` is missing: `sudo apt install -y jq`.

**Predict:** wait about 2 minutes after the pods are Ready (first scrape plus first success). Then roughly 14 targets, all `up`:

- `prometheus` 1
- `kubernetes-nodes` 3 and `kubernetes-nodes-cadvisor` 3
- `kubernetes-apiservers` about 3 (one per K3s server)
- `kubernetes-service-endpoints` 4 or more: three node-exporters on `10.50.0.1x:9100`, one kube-state-metrics, plus anything else in the cluster that carries a `prometheus.io/scrape` annotation (Traefik may)

Anything `down`: print its error with `jq -r '.data.activeTargets[] | select(.health!="up") | [.labels.job, .lastError] | @tsv'`. Do not fix it by guessing, paste me the error. K3s runs the apiserver, scheduler and controller-manager inside one process, so I do not expect scheduler or controller-manager targets, and there is no etcd job here. That is a known gap, not a failure.

Resource check after about 10 minutes (metrics-server ships with K3s):

```bash
kubectl top pod -n monitoring
```

**Predict (estimates, not measurements):** Prometheus 150 to 400 Mi, Grafana 80 to 150 Mi, node-exporters 10 to 30 Mi each, kube-state-metrics 30 to 80 Mi. If Prometheus is over 700 Mi, tell me; that means more series than I assumed.

## Step 5: Grafana

- Browse to `http://grafana.lab.internal`, log in as `admin` with the password you just set.
- Connections, Data sources, Prometheus, **Save & test**. **Predict:** "Successfully queried the Prometheus API." It was provisioned, so you did nothing to create it.
- Dashboards, New, Import, ID **1860** (Node Exporter Full), pick the Prometheus datasource. **Predict:** the Host dropdown lists three instances, and CPU, memory and disk panels fill within a couple of minutes. The import fetches from grafana.com through the Grafana pod, so the Pi network needs internet (it has it). If the import errors, download the JSON on your PC and use Upload.
- Then ID **15757** (Kubernetes / Views / Global) for the kube-state-metrics view. If the panels are empty, the dashboard expects different label names than this chart's scrape job produces; tell me which panels and I will give you the query fix.
- Dashboards as code (provisioned from the repo) is Week 5, together with the F5 controller metrics.

## Step 6: break it on purpose

Port-forward again (`kubectl -n monitoring port-forward svc/prometheus-server 9090:80 >/dev/null 2>&1 &`) and use the query helper below, or the same queries in Grafana, Explore.

```bash
q() { curl -s localhost:9090/api/v1/query --data-urlencode "query=$1" | jq -c '.data.result'; }
q 'count(up{job="kubernetes-service-endpoints"})'
```

Note the number (call it N).

**Break 1: delete one node-exporter pod.**

```bash
P=$(kubectl -n monitoring get pod -l app.kubernetes.io/name=prometheus-node-exporter -o name | head -1)
kubectl -n monitoring delete "$P" --wait=false
kubectl -n monitoring get pod -l app.kubernetes.io/name=prometheus-node-exporter -w
```

**Predict:** the DaemonSet recreates it within about 10 seconds. node-exporter runs with host networking, so the instance label (node IP:9100) stays the same. At most you lose one sample. Run `q 'count(up{job="kubernetes-service-endpoints"})'` and you still get N. A pod that heals itself is not an alert, which is the point.

**Break 2: remove kube-state-metrics.**

```bash
kubectl -n monitoring scale deploy/prometheus-kube-state-metrics --replicas=0
sleep 90
q 'count(up{job="kubernetes-service-endpoints"})'
q 'up{job="kubernetes-service-endpoints"} == 0'
```

**Predict, and this corrects the outline:** the count drops to N-1 and the `== 0` query returns an empty list. The target does not go to `up = 0`, it vanishes, because service discovery drops it as soon as the Service has no endpoints. An alert written as `up == 0` stays silent through this outage. The query that sees it is `absent()`:

```bash
q 'absent(up{job="kubernetes-service-endpoints",service="prometheus-kube-state-metrics"})'
```

**Predict:** `[{"metric":{...},"value":[...,"1"]}]`. If it returns `[]`, the label is not called `service` in this chart; run `q 'up{job="kubernetes-service-endpoints"}'` and look at the label names, then tell me what you see. Restore:

```bash
kubectl -n monitoring scale deploy/prometheus-kube-state-metrics --replicas=1
```

Stop only the port-forward you started: `kill %1` in the same shell, or `kill <the PID you saved>`.

Alert rule to carry into Week 5: Grafana alerts only on disk and memory (things Kuma cannot see), and any "is the exporter gone" rule uses `absent()`, not `up == 0`.

## Step 7: Kuma watches Grafana (5 minutes, keeps one inbox)

Per the monitoring stance: up/down belongs to Kuma, not Grafana. In Kuma add two HTTP(s) monitors, interval 60 s, notification to #lab-alerts:

- `http://grafana.monitoring.svc.cluster.local/api/health` (expect HTTP 200)
- `http://prometheus-server.monitoring.svc.cluster.local/-/healthy` (expect HTTP 200)

Put them in the `apps` status page so Homepage's Apps Uptime counter picks them up. **Predict:** both go Up within a minute. Optional break: re-run Break 2 style on Grafana (`kubectl -n monitoring scale deploy/grafana --replicas=0`), expect Kuma Down and a Discord post in about 2 minutes, then scale back to 1.

## Step 8 (overflow): Homepage card

Append under `Lab-Monitoring:` in `k8s/homepage/config/services.yaml` (same indentation as the Gateway Uptime entry):

```yaml
    - Grafana:
        icon: grafana.png
        href: http://grafana.lab.internal
        description: Metrics and trends
```

Apply it the way you do for Homepage changes. A Prometheus widget (targets up) is possible, but I have not checked the widget's current field names, so look at the Homepage docs page for the Prometheus widget before adding one.

## Finish: update the repo copy of the context

Apply these edits to `CLAUDE-CONTEXT.md` when Parts A and B are done:

- **Where I am**: replace the Thursday part of the Week 4 bullet with: "Thu 2026-12-10: Prometheus chart 31.1.0 and Grafana chart 15.0.0 in k8s/monitoring/ (namespace monitoring, 60 s scrape, 7 d or 8 GB retention, local-path PVCs, Grafana at grafana.lab.internal via Traefik, admin Secret grafana-admin). Kuma monitors Grafana and Prometheus health. CI role delegation: ADR 0005, CI has conditional RBAC Administrator on rg-lab-core-net." Adjust to what actually happened.
- **Ground rules**: add "The CI identity may assign only Network Contributor and Private DNS Zone Contributor, and only inside rg-lab-core-net (ADR 0005). Anything else needs the grant widened on purpose. Do not merge a PR to main that touches terraform/** without the AKS code it depends on: terraform.yml auto-applies lab-core on push."
- **Open items**: remove "CI cannot create role assignments" from the Roadmap bullet (done), add "GitHub-hosted runners cannot reach the private AKS API; pick an in-network runner or az aks command invoke before any kubectl or helm step goes into Actions", and add "node-exporter and kube-state-metrics outage alerts use absent(), not up == 0".
- **Hardware and network or workloads**: add a `monitoring` bullet with the Services (`prometheus-server`, `grafana`), the `local-path` pinning caveat, and the Grafana password rotation note.

If you want 3 to 5 lines for `LEARNING.md` or your Thursday log after the session, ask and I will draft them from what you actually saw.

## Git

The three workflow edits must ride in the same PR as the AKS code (see "Read this before you merge anything"), so they wait for Friday. Everything else can be committed now.

Now (docs and script only, no `terraform/**` change, safe on any branch):

```bash
git add scripts/grant-ci-rbac-delegation.sh docs/adr/0005-ci-role-assignment-delegation.md docs/week-04-thursday.md
```

Monitoring files (Pi cluster only, no Actions trigger):

```bash
git add --chmod=+x k8s/monitoring/apply.sh k8s/monitoring/create-secrets.sh
git add k8s/monitoring/namespace.yaml k8s/monitoring/kustomization.yaml k8s/monitoring/grafana-ingress.yaml k8s/monitoring/prometheus-values.yaml k8s/monitoring/grafana-values.yaml
git add pi/gateway/lab.conf k8s/homepage/config/services.yaml CLAUDE-CONTEXT.md
```

Friday PR with the AKS code (this is where the three workflow edits go):

```bash
git add .github/workflows/terraform.yml .github/workflows/terraform-lab-dispatch.yml .github/workflows/lab-nightly-cleanup.yml
```
