# Lab next steps: Headlamp, config split, ops API

Order: Part 1 (name resolution for the phone) -> Part 2 (Headlamp) -> Part 3 (config split) -> Part 4 (ops API).
Parts 2 and 3 are about an hour each. Part 4 is the multi-evening project.

Things marked **verify** depend on the chart/tool version. Check them with the command given instead of trusting this doc.

---

## Part 1: How the phone reaches `*.lab.internal`

Your ingress hostnames (`home.lab.internal`) only resolve on machines that know about them. The phone on Tailscale won't.
Pick one:

| Option | Effort | Notes |
|---|---|---|
| A. Subnet router + split DNS | Medium | Run `sudo tailscale up --advertise-routes=<lab-subnet>/24` on pi-gw, approve the route in the Tailscale admin console. Run dnsmasq on pi-gw answering `*.lab.internal` with the Traefik IP. In admin console DNS settings, add split DNS for `lab.internal` pointing at pi-gw's tailnet IP. |
| B. Tailscale Kubernetes operator | Higher, best long-term | Each service gets `https://name.<tailnet>.ts.net` with real HTTPS, using `ingressClassName: tailscale`. Needs an OAuth client. Good Helm + operator learning. |
| C. Per-service `tailscale serve` on pi-gw | Low | `tailscale serve --bg --https=8443 http://<traefik-ip>:80` style, one port per app. Quick but clunky. |

Recommendation: do A now (you learn subnet routing and DNS), consider B later.
Test from the phone with Tailscale on and Wi-Fi off: open `http://home.lab.internal`.

---

## Part 2: Deploy Headlamp

Headlamp is a web Kubernetes console. On a phone it is the easiest way to see pods, read logs and restart deployments.

### 2.1 Install with Helm

Install Helm 3 on the machine you run kubectl from (follow helm.sh docs), then:

```bash
helm repo add headlamp https://kubernetes-sigs.github.io/headlamp/
helm repo update
helm show values headlamp/headlamp > headlamp-defaults.yaml   # read this, it is the real source of truth
```

Create `headlamp/values.yaml` in your repo (**verify** key names against `headlamp-defaults.yaml`):

```yaml
ingress:
  enabled: true
  ingressClassName: traefik
  hosts:
    - host: headlamp.lab.internal
      paths:
        - path: /
          type: Prefix
```

Install:

```bash
helm upgrade --install headlamp headlamp/headlamp \
  -n headlamp --create-namespace \
  -f headlamp/values.yaml
kubectl -n headlamp rollout status deploy/headlamp
```

Pin the chart version once it works: add `--version <x.y.z>` and write it in your notes.

### 2.2 Login token with limited rights

Headlamp logs in with a ServiceAccount token. Do not hand it cluster-admin.
`edit` allows restarting deployments and reading most things, but cannot change RBAC or nodes.

```bash
kubectl -n headlamp create serviceaccount headlamp-phone
kubectl create clusterrolebinding headlamp-phone-edit \
  --clusterrole=edit --serviceaccount=headlamp:headlamp-phone
kubectl -n headlamp create token headlamp-phone --duration=24h
```

Paste the token into Headlamp's login page. Re-run the last command when it expires.
If the chart also creates a cluster-admin binding for its own account (**verify** in `headlamp-defaults.yaml`,
look for `clusterRoleBinding`), turn it off in values.

### 2.3 Add it to the homepage

In `services.yaml` add:

```yaml
- Cluster:
    - Headlamp:
        icon: headlamp.png          # if the icon is missing, use si-kubernetes
        href: http://headlamp.lab.internal
        description: Kubernetes console
        siteMonitor: http://headlamp.headlamp.svc:80   # verify service name and port: kubectl -n headlamp get svc
```

Then `./apply.sh`.

### 2.4 Done when

- `http://headlamp.lab.internal` loads from the laptop and from the phone over Tailscale
- You can restart the homepage deployment from the Headlamp UI
- The Headlamp card on the dashboard shows a status dot

---

## Part 3: Split the homepage config into real files

Goal: edit `config/settings.yaml` etc. as normal YAML files, and have config changes roll the pod automatically.

### 3.1 Target layout

```
homepage/
├── apply.sh
├── kustomization.yaml
├── homepage.yaml
├── bg.jpg
├── custom.css
└── config/
    ├── settings.yaml
    ├── services.yaml
    ├── bookmarks.yaml
    ├── widgets.yaml
    └── kubernetes.yaml
```

### 3.2 Extract the files from your existing `config.yaml`

Safest way, no manual de-indenting. Run from the `homepage/` folder (needs `pip install pyyaml`):

```python
import yaml, pathlib
cm = yaml.safe_load(open("config.yaml"))
pathlib.Path("config").mkdir(exist_ok=True)
for name, body in cm["data"].items():
    pathlib.Path("config", name).write_text(body)
    print("wrote", name)
```

Open each file and check it is clean YAML.

### 3.3 Update `kustomization.yaml`

Remove `config.yaml` from `resources` and add a generator. The name `homepage` matches what the Deployment's volume
already references, and Kustomize rewrites it to the hashed name:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: homepage
resources:
  - homepage.yaml
configMapGenerator:
  - name: homepage
    files:
      - config/settings.yaml
      - config/services.yaml
      - config/bookmarks.yaml
      - config/widgets.yaml
      - config/kubernetes.yaml
  - name: homepage-bg
    files:
      - bg.jpg
  - name: homepage-css
    files:
      - custom.css
```

### 3.4 Update `apply.sh`

Delete the `rollout restart` line. A changed file changes the hash, which changes the pod spec, which rolls the pod.

```bash
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
kubectl apply -k .
kubectl -n homepage rollout status deploy/homepage --timeout=300s
kubectl -n homepage get pod,ingress -o wide
```

### 3.5 Apply and clean up

```bash
kubectl kustomize . | head -60        # sanity check first
./apply.sh
kubectl -n homepage get cm            # you will see homepage-<hash> plus the old un-hashed "homepage"
kubectl -n homepage delete cm homepage   # only the old one, only after the new pod is Running
```

Then delete the old `config.yaml` from the repo and commit.

### 3.6 Test it

Change one description in `config/services.yaml`, run `./apply.sh`, and confirm the pod rolled without a manual restart.

---

## Part 4: Ops API (restart node, redeploy service from the phone)

> Replaced 2026-12-23 by [ops/build-1-ops-console.md](../ops/build-1-ops-console.md), which runs in the cluster. Kept for history.

### 4.1 Design decisions

- **Run it on pi-gw as a systemd service bound to `127.0.0.1:8080`**, exposed with `tailscale serve`.
  Reason: `tailscale serve` adds `Tailscale-User-Login` headers identifying the caller. That header is only trustworthy
  when the app is reachable *only* through the local Tailscale proxy. If the API ran in the cluster behind Traefik,
  anyone on the LAN could forge the header.
- **Allowlist of actions.** No endpoint ever accepts a command or arbitrary resource name.
- **Least-privilege Kubernetes access.** The API uses its own ServiceAccount token (kubeconfig), not your admin kubeconfig.
- **Audit log** for every call: who, what, target, result.
- **Node reboot is separate.** The Kubernetes API cannot reboot a node. Handle it with a restricted SSH key (see 4.6).

### 4.2 Phases

1. Read-only: `GET /status` (nodes, deployments, pod counts), simple HTML page, `tailscale serve`
2. Deployment actions: `POST /redeploy/{service}` (rollout restart)
3. Node actions: cordon, drain, reboot with confirmation
4. Discord bot calling the same API
5. Optional: GitOps trigger (flux/argo reconcile) instead of direct restarts

### 4.3 Kubernetes RBAC (phase 1 and 2)

`ops-rbac.yaml`:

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
# read nodes cluster-wide
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ops-api-read
rules:
  - apiGroups: [""]
    resources: [nodes, namespaces]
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
# patch deployments only in the namespaces you allow (repeat per namespace)
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ops-api-deploy
  namespace: homepage
rules:
  - apiGroups: [apps]
    resources: [deployments]
    verbs: [get, list, patch]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ops-api-deploy
  namespace: homepage
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: Role, name: ops-api-deploy }
subjects:
  - { kind: ServiceAccount, name: ops-api, namespace: ops }
```

Create a long-lived token Secret for the SA (needed because the API runs outside the cluster):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: ops-api-token
  namespace: ops
  annotations:
    kubernetes.io/service-account.name: ops-api
type: kubernetes.io/service-account-token
```

Build a kubeconfig from it on pi-gw, `chmod 600`, owned by the service user:

```bash
TOKEN=$(kubectl -n ops get secret ops-api-token -o jsonpath='{.data.token}' | base64 -d)
kubectl -n ops get secret ops-api-token -o jsonpath='{.data.ca\.crt}' | base64 -d > /etc/ops-api/ca.crt
kubectl config --kubeconfig=/etc/ops-api/kubeconfig set-cluster lab --server=https://<api-server>:6443 --certificate-authority=/etc/ops-api/ca.crt --embed-certs=true
kubectl config --kubeconfig=/etc/ops-api/kubeconfig set-credentials ops-api --token="$TOKEN"
kubectl config --kubeconfig=/etc/ops-api/kubeconfig set-context lab --cluster=lab --user=ops-api
kubectl config --kubeconfig=/etc/ops-api/kubeconfig use-context lab
```

Test the limits: `kubectl --kubeconfig=/etc/ops-api/kubeconfig auth can-i delete pods -n homepage` must say `no`.

### 4.4 App skeleton (FastAPI)

`app.py`:

```python
import json, datetime, logging
from fastapi import FastAPI, Request, HTTPException
from fastapi.responses import HTMLResponse
from kubernetes import client, config

ALLOWED_USERS = {"you@example.com"}          # your Tailscale login
SERVICES = {"homepage": ("homepage", "homepage")}   # name -> (namespace, deployment)

config.load_kube_config("/etc/ops-api/kubeconfig")
apps = client.AppsV1Api()
core = client.CoreV1Api()

audit = logging.getLogger("audit")
audit.addHandler(logging.FileHandler("/var/log/ops-api/audit.log"))
audit.setLevel(logging.INFO)

app = FastAPI()

def who(request: Request) -> str:
    if request.client.host != "127.0.0.1":           # only the local tailscale proxy may call us
        raise HTTPException(403)
    user = request.headers.get("Tailscale-User-Login")
    if user not in ALLOWED_USERS:
        raise HTTPException(403)
    return user

def log(user, action, target, result):
    audit.info(json.dumps({"ts": datetime.datetime.utcnow().isoformat() + "Z",
                           "user": user, "action": action, "target": target, "result": result}))

@app.get("/status")
def status(request: Request):
    who(request)
    return [{"node": n.metadata.name,
             "ready": next(c.status for c in n.status.conditions if c.type == "Ready")}
            for n in core.list_node().items]

@app.post("/redeploy/{svc}")
def redeploy(svc: str, request: Request):
    user = who(request)
    if svc not in SERVICES:
        raise HTTPException(404)
    ns, name = SERVICES[svc]
    body = {"spec": {"template": {"metadata": {"annotations": {
        "kubectl.kubernetes.io/restartedAt": datetime.datetime.utcnow().isoformat() + "Z"}}}}}
    apps.patch_namespaced_deployment(name, ns, body)   # same thing `rollout restart` does
    log(user, "redeploy", svc, "ok")
    return {"ok": True}

@app.get("/", response_class=HTMLResponse)
def index(request: Request):
    who(request)
    return open("index.html").read()
```

`index.html`: a single page with one button per service that does `fetch('/redeploy/homepage', {method:'POST'})` and shows
the result. Add a web app manifest so it can be added to the phone home screen.

### 4.5 Run it

```bash
python3 -m venv /opt/ops-api/venv
/opt/ops-api/venv/bin/pip install fastapi uvicorn kubernetes
```

`/etc/systemd/system/ops-api.service`:

```ini
[Unit]
Description=Lab ops API
After=network-online.target

[Service]
User=opsapi
WorkingDirectory=/opt/ops-api
ExecStart=/opt/ops-api/venv/bin/uvicorn app:app --host 127.0.0.1 --port 8080
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl enable --now ops-api
tailscale serve --bg 8080          # HTTPS inside the tailnet; check `tailscale serve status`
```

Open the URL shown by `tailscale serve status` from the phone.

Tailscale ACL: only allow your phone to reach pi-gw on 443. Example policy fragment (adjust names to yours):

```json
{"action": "accept", "src": ["tag:phone"], "dst": ["tag:lab:443"]}
```

### 4.6 Node reboot (phase 3)

1. Cordon and drain through the API first. This needs `nodes` `patch` and `pods/eviction` `create` in RBAC. Add only when you build this phase.
2. The reboot itself runs over SSH with a dedicated key that can do one thing. In each node's `~/.ssh/authorized_keys`:
   ```
   command="sudo /usr/sbin/reboot",no-pty,no-port-forwarding,no-agent-forwarding ssh-ed25519 AAAA... ops-api
   ```
   and a sudoers entry allowing only that command for that user (`NOPASSWD: /usr/sbin/reboot`).
3. The endpoint takes a node name from an allowlist, requires a `confirm=true` field, drains, reboots, and logs the result.
4. After the node returns, uncordon (a "node is back" check in `/status`).

### 4.7 Done when

- `/status` shows all three nodes from the phone
- Redeploying homepage from the phone restarts the pod, and the audit log has a line for it
- A request from a non-allowed user (or direct from LAN) gets 403
- `auth can-i` proves the API cannot delete pods or read secrets

### 4.8 Ideas after that

- Discord slash commands calling the API, restricted by role
- Add a "Ops" card to homepage linking to the API page
- Replace direct restarts with a GitOps reconcile once you add Flux or Argo
- Package the app in a container and run it in-cluster behind the Tailscale operator (Part 1 option B), then drop the header trust concern by using the operator's identity handling (**verify** current operator docs first)
