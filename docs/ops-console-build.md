# Ops console: finish Part 4 (OVERFLOW J1)

A phone page that shows the three nodes and restarts three services: Homepage, Uptime Kuma and the sandbox `web` app. It replaces Part 4 of [lab-next-steps-plan.md](lab-next-steps-plan.md). It also completes A3 and answers A2, and J8 (the first map step) asks for A3 first.

- **Time:** about two 1-hour sessions. Session 1 is steps 1 to 4 (code, merged). Session 2 is steps 5 to 9 (cluster).
- **Cost:** free.
- **Tested before you got it:** the Python and its tests, with your pinned packages against a fake Kubernetes API. **Not tested:** anything on your real cluster. That is what steps 5 to 8 are for.

## 1. The design, and your ADR

**Problem:** restart an allowlisted service from the phone, know who did it, and keep the damage small if the app is hijacked.

Part 4 put the API on pi-gw. Your Tailscale operator runbook (section 9) later changed that to in-cluster, because the Tailscale Ingress also passes the caller's identity.

| Option | Good | Bad |
|---|---|---|
| A. pi-gw service (the old Part 4) | Page still loads if the cluster is down | Needs a cluster token that never expires, stored on the gateway. A second place to deploy and patch |
| B. In-cluster, own Deployment, lab-api image | No stored token: Kubernetes issues a short-lived one and rotates it. Same build and deploy path you already have | Other pods could fake the identity header, so it depends on a NetworkPolicy that works |
| C. Add buttons to the running lab-api | Least work | Write access lands in the app that Homepage reads with no login |

My recommendation is **B**, and the steps below build it. Write your own pick in `docs/adr/0008-ops-console.md` first. If you pick A, stop here and tell me, because the files change.

**One risk to put in the ADR:** permission to patch a Deployment is stronger than "restart". Whoever holds it can change the image or mount any Secret in that namespace. RBAC cannot limit a patch to the restart annotation.

- In `homepage`, that exposes the Grafana widget login.
- In `kuma`, it exposes Kuma's data volume, which holds its alert settings.
- In `sandbox`, it exposes the scenario webhook and tokens that only work inside the sandbox.
- In `pulse`, it would expose the Discord webhooks and Kuma push URLs. So **leave `pulse` out**, which is where your file stopped. Restart lab-api from Headlamp.

## 2. Fix up the two files you made

**`k8s/ops/ops-api-token.yaml`: delete it.** Only the pi-gw design needed it. It was never committed.

```powershell
Remove-Item k8s\ops\ops-api-token.yaml
```

If you already applied it, run this on node2 too:

```bash
kubectl -n ops delete secret ops-api-token --ignore-not-found
```

**`k8s/ops/ops-rbac.yaml`: replace the contents.** Yours was valid. Four changes: `pulse` is gone, `kuma` and `sandbox` are added, each write rule names one Deployment instead of every Deployment in the namespace, and unused reads are dropped.

**New block, or add to the current one?** A Role only works inside its own namespace, so:

| The service is in | Do this |
|---|---|
| A namespace with no block yet | Copy the whole block (Role **and** RoleBinding) and change `namespace` in both `metadata` sections, plus `resourceNames` |
| A namespace that already has a block | Add the name to that block's `resourceNames`, such as `[homepage, other-app]` |

The `subjects` line never changes. It says who gets the access, and that is always `ops-api` in `ops`.

<!-- file: k8s/ops/ops-rbac.yaml -->
```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: ops
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: ops-api
  namespace: ops
---
# Read nodes cluster-wide.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ops-api-read
rules:
  - apiGroups: [""]
    resources: [nodes]
    verbs: [get, list]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: ops-api-read
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-api-read }
subjects:
  - { kind: ServiceAccount, name: ops-api, namespace: ops }
---
# One block (Role + RoleBinding) per namespace. Also add the Deployment to SERVICES in
# lab-api/app/ops.py. Patch can also change the image or mount a Secret, so think before
# adding a namespace.
#
# homepage
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ops-api-deploy
  namespace: homepage
rules:
  - apiGroups: [apps]
    resources: [deployments]
    resourceNames: [homepage]
    verbs: [get, patch]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ops-api-deploy
  namespace: homepage
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: Role, name: ops-api-deploy }
subjects:
  - { kind: ServiceAccount, name: ops-api, namespace: ops }
---
# kuma
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ops-api-deploy
  namespace: kuma
rules:
  - apiGroups: [apps]
    resources: [deployments]
    resourceNames: [uptime-kuma]
    verbs: [get, patch]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ops-api-deploy
  namespace: kuma
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: Role, name: ops-api-deploy }
subjects:
  - { kind: ServiceAccount, name: ops-api, namespace: ops }
---
# sandbox
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ops-api-deploy
  namespace: sandbox
rules:
  - apiGroups: [apps]
    resources: [deployments]
    resourceNames: [web]
    verbs: [get, patch]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ops-api-deploy
  namespace: sandbox
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: Role, name: ops-api-deploy }
subjects:
  - { kind: ServiceAccount, name: ops-api, namespace: ops }
```

## 3. The app and its tests

New file `lab-api/app/ops.py`:

<!-- file: lab-api/app/ops.py -->
```python
"""Lab ops console: a status board plus a short allowlist of actions, for the phone.

Runs from the lab-api image as its own Deployment (k8s/ops) with its own ServiceAccount.
Identity comes from a header that the Tailscale Ingress proxy sets. That header is only
trustworthy because k8s/ops/netpol.yaml lets nothing else in the cluster reach this pod.
"""

import json
import os
from datetime import UTC, datetime
from pathlib import Path
from typing import Annotated

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import HTMLResponse

TIMEOUT_SECONDS = 10
PAGE = (Path(__file__).parent / "ops.html").read_text(encoding="utf-8")

# The allowlist: name in the URL -> (namespace, deployment). Adding a line here does nothing
# until k8s/ops/ops-rbac.yaml grants the same deployment. Both have to agree.
SERVICES = {
    "homepage": ("homepage", "homepage"),
    "kuma": ("kuma", "uptime-kuma"),
    "sandbox-web": ("sandbox", "web"),
}

app = FastAPI(title="Lab ops", docs_url=None, redoc_url=None, openapi_url=None)


def allowed_users() -> set[str]:
    # Empty or missing means nobody gets in.
    raw = os.environ.get("OPS_ALLOWED_USERS", "")
    return {u.strip().lower() for u in raw.split(",") if u.strip()}


def audit(user: str, action: str, target: str, result: str) -> None:
    now = datetime.now(UTC).isoformat(timespec="seconds")
    print(json.dumps({"audit": True, "ts": now, "user": user, "action": action,
                      "target": target, "result": result}), flush=True)


def caller(request: Request, tailscale_user_login: Annotated[str | None, Header()] = None) -> str:
    user = (tailscale_user_login or "").strip().lower()
    if user not in allowed_users():
        audit(user or "none", request.method, request.url.path, "denied")
        raise HTTPException(403, f"not allowed: {user or 'no Tailscale identity'}")
    return user


Caller = Annotated[str, Depends(caller)]


def apis():
    # Built per call, so importing this module never needs a cluster.
    from kubernetes import client, config

    try:
        config.load_incluster_config()
    except config.ConfigException:
        config.load_kube_config()
    return client.CoreV1Api(), client.AppsV1Api()


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


def service_status(apps, name: str) -> dict:
    namespace, deployment = SERVICES[name]
    try:
        d = apps.read_namespaced_deployment(deployment, namespace, _request_timeout=TIMEOUT_SECONDS)
    except Exception as exc:  # one unreadable service must not hide the others
        reason = "no access" if getattr(exc, "status", None) == 403 else "unknown"
        return {"name": name, "ready": 0, "want": 0, "settled": False, "problem": reason}
    want = d.spec.replicas or 0
    settled = (
        (d.status.observed_generation or 0) >= d.metadata.generation
        and (d.status.updated_replicas or 0) == want
        and (d.status.replicas or 0) == want
        and (d.status.available_replicas or 0) == want
    )
    return {"name": name, "ready": d.status.ready_replicas or 0, "want": want,
            "settled": settled, "problem": None}


@app.get("/status")
def status(user: Caller) -> dict:
    try:
        core, apps = apis()
        nodes = [
            {"name": n.metadata.name,
             "ready": any(c.type == "Ready" and c.status == "True" for c in n.status.conditions or []),
             "cordoned": bool(n.spec.unschedulable)}
            for n in core.list_node(_request_timeout=TIMEOUT_SECONDS).items
        ]
    except Exception as exc:
        raise HTTPException(503, f"cluster unreachable: {type(exc).__name__}")
    services = [service_status(apps, name) for name in SERVICES]
    return {"user": user, "nodes": sorted(nodes, key=lambda n: n["name"]), "services": services}


@app.post("/redeploy/{service}")
def redeploy(service: str, user: Caller, x_ops_action: Annotated[str | None, Header()] = None) -> dict:
    # Another website open on the phone could make the browser POST here, and Tailscale would
    # add a valid identity. A custom header stops that: browsers will not send one cross-site
    # without permission, which this app never gives.
    if x_ops_action != "redeploy":
        audit(user, "redeploy", service, "denied: missing header")
        raise HTTPException(403, "missing X-Ops-Action header")
    if service not in SERVICES:
        audit(user, "redeploy", service, "denied: not in allowlist")
        raise HTTPException(404, "not in the allowlist")
    namespace, deployment = SERVICES[service]
    stamp = datetime.now(UTC).isoformat(timespec="seconds")
    # The same change `kubectl rollout restart` makes.
    body = {"spec": {"template": {"metadata": {"annotations": {
        "kubectl.kubernetes.io/restartedAt": stamp}}}}}
    try:
        _core, apps = apis()
        apps.patch_namespaced_deployment(deployment, namespace, body, _request_timeout=TIMEOUT_SECONDS)
    except Exception as exc:
        audit(user, "redeploy", service, f"failed: {type(exc).__name__} {getattr(exc, 'status', '')}".strip())
        raise HTTPException(502, "the cluster refused or did not answer, see the audit log")
    audit(user, "redeploy", service, "ok")
    return {"ok": True, "restarted_at": stamp}


@app.get("/", response_class=HTMLResponse)
def index(user: Caller) -> str:
    return PAGE
```

New file `lab-api/app/ops.html`, in the same folder. `ops.py` reads it when the app starts:

<!-- file: lab-api/app/ops.html -->
```html
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Lab ops</title>
<style>
body{margin:0 auto;max-width:480px;padding:20px;background:#13122b;color:#ebe9fb;font:17px/1.45 system-ui}
h1{font-size:22px} h2{font-size:15px;color:#b6b2dc;margin-top:28px}
.row{display:flex;justify-content:space-between;align-items:center;gap:12px;background:#1e1c40;
border-radius:10px;padding:12px 14px;margin:8px 0}
.bad{color:#ff8f7a} .warn{color:#ffd76a}
button{font:inherit;min-height:44px;padding:0 16px;border:0;border-radius:8px;background:#c0aaff;color:#13122b}
button:disabled{opacity:.5}
#msg{min-height:1.5em;color:#b6b2dc}
</style></head><body>
<h1>Lab ops</h1><div id="msg" role="status">Loading</div>
<h2>Nodes</h2><div id="nodes"></div><h2>Services</h2><div id="services"></div>
<script>
const $ = id => document.getElementById(id);
const say = t => { $("msg").textContent = t; };
function row(name, state, cls, button) {
  const r = document.createElement("div"); r.className = "row";
  const n = document.createElement("span"); n.textContent = name;
  const s = document.createElement("span"); s.textContent = state; s.className = cls;
  r.append(n, s); if (button) r.append(button); return r;
}
async function call(path, options) {
  const res = await fetch(path, options);
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.detail || "HTTP " + res.status);
  return body;
}
async function refresh() {
  try {
    const s = await call("/status");
    $("nodes").replaceChildren(...s.nodes.map(n => row(n.name,
      !n.ready ? "Not ready" : n.cordoned ? "Cordoned" : "Ready",
      !n.ready ? "bad" : n.cordoned ? "warn" : "")));
    $("services").replaceChildren(...s.services.map(v => {
      const b = document.createElement("button");
      b.textContent = "Restart"; b.disabled = !v.settled; b.onclick = () => restart(v.name);
      const state = v.problem || v.ready + "/" + v.want + (v.settled ? " ready" : " rolling out");
      return row(v.name, state, v.problem ? "bad" : v.settled ? "" : "warn", b);
    }));
    say("Updated " + new Date().toLocaleTimeString() + " as " + s.user);
  } catch (e) { say("Stale: " + e.message); }
}
async function restart(name) {
  if (!confirm("Restart " + name + "?")) return;
  try {
    await call("/redeploy/" + name, {method: "POST", headers: {"X-Ops-Action": "redeploy"}});
    await refresh();
  } catch (e) { say("Failed: " + e.message); }
}
refresh(); setInterval(refresh, 5000);
</script></body></html>
```

New file `lab-api/tests/test_apps.py`. It imports `app.main` and `app.ops`, which is what A3 asks for:

<!-- file: lab-api/tests/test_apps.py -->
```python
"""Imports the real web apps, so a typo in main.py or ops.py fails the pull request.

Calls the functions directly, so no cluster and no test client are needed.
"""

import os
import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from fastapi import HTTPException

import app.main
from app import ops

REQUEST = SimpleNamespace(method="GET", url=SimpleNamespace(path="/status"))
ME = "me@example.com"


class MainTest(unittest.TestCase):
    def test_healthz(self):
        self.assertEqual(app.main.healthz(), {"ok": True})


@patch("app.ops.audit")
class OpsTest(unittest.TestCase):
    def assert_refused(self, code, func, *args):
        with self.assertRaises(HTTPException) as caught:
            func(*args)
        self.assertEqual(caught.exception.status_code, code)

    def test_empty_allowlist_refuses_everyone(self, _audit):
        with patch.dict(os.environ, {"OPS_ALLOWED_USERS": ""}):
            self.assert_refused(403, ops.caller, REQUEST, ME)
            self.assert_refused(403, ops.caller, REQUEST, None)

    def test_only_listed_users_get_in(self, _audit):
        with patch.dict(os.environ, {"OPS_ALLOWED_USERS": ME}):
            self.assertEqual(ops.caller(REQUEST, "Me@Example.com"), ME)
            self.assert_refused(403, ops.caller, REQUEST, "friend@example.com")
            self.assert_refused(403, ops.caller, REQUEST, None)

    def test_refused_requests_never_reach_the_cluster(self, _audit):
        with patch("app.ops.apis") as apis:
            self.assert_refused(403, ops.redeploy, "homepage", ME, None)
            self.assert_refused(404, ops.redeploy, "lab-api", ME, "redeploy")
            apis.assert_not_called()

    def test_one_unreadable_service_does_not_hide_the_others(self, _audit):
        apps = MagicMock()
        apps.read_namespaced_deployment.side_effect = RuntimeError("boom")
        self.assertEqual(ops.service_status(apps, "kuma")["problem"], "unknown")

    def test_redeploy_patches_the_listed_deployment(self, audit):
        apps = MagicMock()
        with patch("app.ops.apis", return_value=(MagicMock(), apps)):
            self.assertTrue(ops.redeploy("homepage", ME, "redeploy")["ok"])
        self.assertEqual(apps.patch_namespaced_deployment.call_args.args[:2], ("homepage", "homepage"))
        audit.assert_called_once_with(ME, "redeploy", "homepage", "ok")


if __name__ == "__main__":
    unittest.main()
```

**`.github/workflows/lab-api.yml`**: in the `test` job, keep the `actions/checkout@v6` step, and replace the `Unit tests (standard library only)` step with these three:

```yaml
      - uses: actions/setup-python@v7
        with:
          python-version: "3.13"
      - name: Install the pinned packages
        working-directory: lab-api
        run: pip install -r requirements.txt
      - name: Unit tests
        working-directory: lab-api
        run: python -m unittest discover -s tests -t . -v
```

**Version bump:** change `0.1.4` to `0.1.5` on one line in each of these five files:

- `.github/workflows/lab-api.yml` (`VERSION`)
- `lab-api/app/main.py`
- `k8s/pulse/lab-api.yaml`
- `k8s/pulse/digest.yaml`
- `k8s/triage/cronjob.yaml`

Leave `k8s/sandbox` on 0.1.2.

Check (PowerShell). Expect no output:

```powershell
git grep -n "0\.1\.4" -- "*.yaml" "*.yml" "*.py"
```

## 4. The Kubernetes files, then merge

New file `k8s/ops/ops-api.yaml`:

<!-- file: k8s/ops/ops-api.yaml -->
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ops-api
  namespace: ops
spec:
  replicas: 1
  selector:
    matchLabels:
      app: ops-api
  template:
    metadata:
      labels:
        app: ops-api
    spec:
      serviceAccountName: ops-api   # ops-rbac.yaml
      securityContext:
        runAsNonRoot: true
        runAsUser: 10001
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: ops-api
          image: ghcr.io/wakethelight/lab-api:0.1.5
          imagePullPolicy: IfNotPresent
          command: ["uvicorn", "app.ops:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
          ports:
            - containerPort: 8080
          env:
            - name: OPS_ALLOWED_USERS
              valueFrom:
                secretKeyRef:
                  name: ops-allowed-users   # set-allowed-users.sh
                  key: users
                  optional: true            # missing = nobody gets in
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: ["ALL"]
          resources:
            requests: { cpu: 20m, memory: 64Mi }
            limits: { memory: 256Mi }
          readinessProbe:
            httpGet: { path: /healthz, port: 8080 }
            periodSeconds: 10
          livenessProbe:
            httpGet: { path: /healthz, port: 8080 }
            initialDelaySeconds: 10
            periodSeconds: 20
---
apiVersion: v1
kind: Service
metadata:
  name: ops-api
  namespace: ops
spec:
  selector:
    app: ops-api
  ports:
    - port: 8080
      targetPort: 8080
```

New file `k8s/ops/netpol.yaml`:

<!-- file: k8s/ops/netpol.yaml -->
```yaml
# The app trusts the Tailscale identity header, and any pod could fake that header.
# So only pods in the tailscale namespace may connect.
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: ops-api-from-tailscale-only
  namespace: ops
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: tailscale
      ports:
        - protocol: TCP
          port: 8080
```

New file `k8s/ops/ingress-ts.yaml`:

<!-- file: k8s/ops/ingress-ts.yaml -->
```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: ops-ts
  namespace: ops
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: ops-api
      port:
        number: 8080
  tls:
    - hosts:
        - ops
```

New file `k8s/ops/kustomization.yaml`:

<!-- file: k8s/ops/kustomization.yaml -->
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ops-rbac.yaml
  - netpol.yaml
  - ops-api.yaml
  - ingress-ts.yaml
```

New file `k8s/ops/apply.sh`:

<!-- file: k8s/ops/apply.sh -->
```bash
#!/usr/bin/env bash
# Idempotent. Needs the namespaces it writes Roles into.
set -euo pipefail
cd "$(dirname "$0")"
kubectl get ns homepage kuma sandbox >/dev/null
kubectl apply -k .
kubectl -n ops rollout status deploy/ops-api --timeout=180s
kubectl -n ops get pod,svc,ingress,networkpolicy
kubectl -n ops get secret ops-allowed-users >/dev/null 2>&1 \
  || echo "Note: no allowed users yet, so everyone gets a 403. Next: bash k8s/ops/set-allowed-users.sh"
```

New file `k8s/ops/set-allowed-users.sh`. The login is an email address and the repo is public, so it stays out of git:

<!-- file: k8s/ops/set-allowed-users.sh -->
```bash
#!/usr/bin/env bash
# Sets who may use the ops console. Replaces the whole list.
set -euo pipefail
kubectl get ns ops >/dev/null 2>&1 || { echo "Run k8s/ops/apply.sh first." >&2; exit 1; }
read -rp "Allowed Tailscale logins, comma separated: " USERS
USERS="${USERS//[[:space:]]/}"
if [ -z "$USERS" ]; then echo "Nothing entered. Nothing changed." >&2; exit 1; fi
kubectl -n ops create secret generic ops-allowed-users --from-literal="users=${USERS}" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n ops rollout restart deploy/ops-api   # the pod reads the list only when it starts
kubectl -n ops rollout status deploy/ops-api --timeout=120s
```

Commit from the PC (PowerShell):

```powershell
git switch -c lab/ops-console
git add docs/ops-console-build.md
git add docs/adr/0008-ops-console.md
git add .github/workflows/lab-api.yml
git add lab-api/app/main.py
git add lab-api/app/ops.py
git add lab-api/app/ops.html
git add lab-api/tests/test_apps.py
git add k8s/pulse/lab-api.yaml
git add k8s/pulse/digest.yaml
git add k8s/triage/cronjob.yaml
git add k8s/ops/ops-rbac.yaml
git add k8s/ops/ops-api.yaml
git add k8s/ops/netpol.yaml
git add k8s/ops/ingress-ts.yaml
git add k8s/ops/kustomization.yaml
git add k8s/ops/apply.sh
git add k8s/ops/set-allowed-users.sh
git status --short
git commit -m "Ops console: status and restarts (lab-api 0.1.5)"
git push -u origin lab/ops-console
```

- **Predict:** `git status` does not list `ops-api-token.yaml`. On the pull request, the `test` job passes and `image` is skipped.
- **Break it on purpose (finishes A3):** misspell `FastAPI(` as `FastAP(` in `main.py`, then commit and push. The PR should turn red. Fix it and push again.
- Merge, then wait for the `image` job on main to go green. **Do not start step 5 before that**, or the pods sit in `ImagePullBackOff`.

## 5. Deploy it with nobody allowed in

On node2, from the repo folder:

```bash
git pull
bash k8s/pulse/apply.sh
bash k8s/triage/apply.sh
bash k8s/ops/apply.sh
```

**Predict:** the `ops-api` pod reaches `1/1 Running`, the Ingress address shows `ops.tail1e129f.ts.net` after a minute or so, and the script prints the "no allowed users yet" note.

## 6. Prove the NetworkPolicy works (this also answers A2)

Do this **before** you allow anyone. If the policy is not enforced, any pod can pretend to be you. K3s includes a policy controller that is on by default, and `k3s-server.sh` does not turn it off, so I expect this to pass. It has never been tested in this lab.

```bash
forge() {
  kubectl -n default delete pod forge --ignore-not-found >/dev/null 2>&1
  kubectl -n default run forge --restart=Never --image=curlimages/curl:8.10.1 -- \
    curl -s -m 5 -w ' [%{http_code}]\n' -H 'Tailscale-User-Login: forged@example.com' \
    http://ops-api.ops.svc.cluster.local:8080/status
  sleep 15
  echo "--- result:"
  kubectl -n default logs forge
  kubectl -n default delete pod forge >/dev/null
}
```

Pasting that only defines `forge`. Type `forge` on its own line to run it.

| Run | Predict |
|---|---|
| `forge` | `[000]`, meaning curl never got an answer. Blocked |
| `kubectl -n ops delete networkpolicy ops-api-from-tailscale-only` then `forge` | `not allowed: forged@example.com` and `[403]`. **The app believed the fake name.** Only the empty list stopped it |
| `kubectl apply -k k8s/ops` then `forge` | `[000]` again |

**Stop if the first or third run shows `[403]`.** Do not do step 7. Send me the output.

## 7. Allow yourself

1. On the phone with Tailscale on, open `https://ops.tail1e129f.ts.net`. The first load can take a minute while the certificate is issued.
2. **Predict:** `{"detail":"not allowed: <your login>"}`. That is the proof that an unlisted user gets a 403, and it shows the exact login to type next.
3. On node2, enter that login:

   ```bash
   bash k8s/ops/set-allowed-users.sh
   ```

4. Reload. **Predict:** three nodes, all Ready, then `homepage 1/1 ready`, `kuma 1/1 ready` and `sandbox-web 2/2 ready`.

If step 2 says `no Tailscale identity`, the device you are using is tagged. Tailscale only sends a login for devices that belong to a user.

## 8. Restart all three, and check the limits

Restart them one at a time, and watch each from node2 with `kubectl -n <namespace> get pods -w` (Ctrl+C to stop):

| Service | Namespace | Predict | Why |
|---|---|---|---|
| homepage | `homepage` | New pod starts and becomes Ready, **then** the old one stops. The page stays up | RollingUpdate, the default. Kubernetes adds the new pod first |
| kuma | `kuma` | Old pod stops **first**, then the new one starts. Kuma is down for roughly 30 seconds | `strategy: Recreate`, because its volume allows one writer |
| sandbox-web | `sandbox` | Two pods are replaced one after the other. The page may show `2/2 rolling out` | RollingUpdate with 2 replicas |

- Kuma misses its checks while it is down, so a gap in its graphs is normal. The Healthchecks alert has a 10-minute grace period, so it should stay quiet.
- **Worth trying during a sandbox drill:** restart `sandbox-web` while a fault such as `bad-image` is active. It will not fix it. A restart runs the same broken spec again.

Then read the audit log:

```bash
kubectl -n ops logs deploy/ops-api | grep '"audit"'
```

**Predict:** three lines with your login, `redeploy`, the service name and `ok`. This log goes away when the pod is replaced, which is fine for v1.

Now the permissions:

```bash
SA=system:serviceaccount:ops:ops-api
kubectl auth can-i patch deployment/homepage -n homepage --as=$SA   # yes
kubectl auth can-i patch deployment/uptime-kuma -n kuma  --as=$SA   # yes
kubectl auth can-i patch deployment/web      -n sandbox  --as=$SA   # yes
kubectl auth can-i patch deployment/lab-api  -n pulse    --as=$SA   # no
kubectl auth can-i delete pods               -n homepage --as=$SA   # no
kubectl auth can-i get secrets               -n homepage --as=$SA   # no (but see the patch risk in step 1)
```

**Break it on purpose:** remove one namespace's binding.

```bash
kubectl -n kuma delete rolebinding ops-api-deploy
```

**Predict:** within about 5 seconds `kuma` shows "no access" and its button greys out, while the other two keep working. That is why each namespace needs its own block. Restore it with `kubectl apply -k k8s/ops`.

### Adding another service later

1. `k8s/ops/ops-rbac.yaml`: new block, or a new name in `resourceNames` (table in step 2).
2. `lab-api/app/ops.py`: one line in `SERVICES`, as `"button-name": ("namespace", "deployment-name")`.
3. Bump the version as in step 3, merge, wait for the image, then apply on node2.

Find the exact names with `kubectl get deploy -A`. If you do only step 1, no button appears. If you do only step 2, the button says "no access".

## 9. Finish

**Homepage card:** add this under `- Cluster:` in `k8s/homepage/config/services.yaml`, then run its `apply.sh` on node2 after the pull. It has no `siteMonitor` on purpose, because the NetworkPolicy would block it.

```yaml
    - Ops:
        icon: mdi-restart
        href: https://ops.tail1e129f.ts.net
        description: Node status and restarts
```

**Old plan:** add this line under the `## Part 4` heading in `docs/lab-next-steps-plan.md`:

```markdown
> Replaced 2026-12-23 by [ops-console-build.md](ops-console-build.md), which runs in the cluster. Kept for history.
```

```powershell
git add k8s/homepage/config/services.yaml
git add docs/lab-next-steps-plan.md
git commit -m "Link the ops console from Homepage, mark the old Part 4 as replaced"
git push
```

**Done when**

- The phone shows all three nodes.
- Restarting each of the three services from the phone leaves an audit line.
- An unlisted login gets a 403, and a pod inside the cluster cannot connect at all.

That covers A2, A3 and J1 in OVERFLOW.md.

**Left out on purpose:** rebooting nodes from the phone. It needs an SSH key that can reboot your etcd members, and SSH over Tailscale already does the job.

## What comes next for the map

The map does not use this app's permissions. It is read-only and gets its own `map-reader` account. What you reuse is the CI test, the Tailscale Ingress pattern, a proven NetworkPolicy and the Midnight colors.

1. **J8**: `/api/v1/overview`, the data behind the map. Start here.
2. **J9**: a plain list page of that data.
3. **J10**: the isometric map.
4. **J11**: live Azure blocks. This one waits on I4 (federated sign-in), or a written reason to skip it.
