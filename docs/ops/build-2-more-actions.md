# Ops console, part 2: see more, do more (OVERFLOW J16)

The Ops page gets the map's colors, three new powers and one it loses:

- **See:** pods, events and the log of an app, with passwords blacked out.
- **Do:** restart seven apps instead of three, cordon and uncordon a node, start four jobs by hand.
- **Loses:** the right to change a Deployment. That was the risk you accepted in ADR 0008, and it is no longer needed.

**Before you start:** the live map version 2 (`docs/live-map/build-4-map-v2.md`) is live. This guide uses its colors and its list of apps. The Jobs, Connections and Azure pages can come before or after.

- **Time:** three sessions of about an hour.
- **Cost:** free.
- **You write three pieces:** a line in the list of apps (1.2), the cordon rule (1.3) and a ClusterRole (2.2). Answers are at the bottom.

| Session | You end with |
|---|---|
| 1. The page | The new Ops page on your PC, with a made-up cluster |
| 2. The rights, and shipping it | The real page, and the old rights gone |
| 3. Use it | One broken app found and fixed without a terminal |

## What was tested, and what was not

- **Tested:** I followed this guide from a copy of version 2 of the map, with the blanks filled in. All 106 tests pass with your pinned packages. I clicked through the page in Chrome at computer and phone width.
- **Tested against a real Kubernetes 1.37 API server,** signed in as `ops-api` with these exact rights: restart, cordon, a refused second cordon, starting a job, and a refused second start. Changing a Deployment and reading Secrets were refused.
- **Not tested:** your cluster, real logs (my test server runs no containers), the image build, and Windows itself.

## Design, and your ADR

**How should a restart work?**

| Option | Good | Bad |
|---|---|---|
| A. Patch the Deployment, as today | Smooth: the new pod starts before the old one stops | The same right can change the image or mount any Secret. In `headlamp` that is the cluster-admin token |
| B. Evict the pods, and let the Deployment replace them | Can't change anything. Respects a PodDisruptionBudget | An app with one copy is away for some seconds |
| C. Delete the pods | Same effect as B | Ignores a PodDisruptionBudget |

I recommend **B**, and the steps build it. With A, adding `headlamp` would give this page the whole cluster.

**What never goes on this page:**

- **Drain.** It has to evict pods in every namespace, including the Ops pod itself. That stays in the terminal, and later in B18.
- **Anything in `pulse`.** Whoever may create a Job in a namespace can read every Secret in it. Yours are the Discord webhooks.
- **Details of the sandbox.** Logs, events and pod counts would give drill answers away. It gets a button and nothing else.
- **Reboots.** The reason in ADR 0008 still holds.

**The risk that stays:** the Jobs right in `triage` and `sandbox` has the same problem as in `pulse`: a hijacked Ops page could read their Secrets. Cordon needs `patch` on nodes, which can also change labels and taints. Decide if you accept that.

Write **`docs/adr/0012-ops-console-actions.md`** yourself:

```markdown
# 0012: What the ops console may do, version 2

- Status: accepted
- Date:

## Context

Version 1 restarts three apps by patching their Deployments. That right can also change an image or mount a Secret (ADR 0008). I want more actions without more of that risk.

## Decision

**My pick:**

**Because:**

**What I give up:**

**What would change my mind:**

## Consequences

- **The risk I accept:**
- **Left out on purpose:**
- **Replaces:** the accepted patch risk in ADR 0008. The rest of 0008 stays, above all the NetworkPolicy.
```

---

# Session 1: the page

## 1.1 Branch (PC)

From the repo folder:

```powershell
git switch main
git pull
git switch -c lab/ops-v2
& $HOME\venvs\lab-api\Scripts\Activate.ps1
cd lab-api
python -m unittest discover -s tests -t .
```

**Expect:** `(lab-api)` in front of your prompt, and `Ran 91 tests ... OK` (102 if you did the Jobs, Connections and Azure pages first). **Everything in Session 1 runs from `lab-api`, in this one window.**

## 1.2 You write 1: the list

**Paste.** Replace the whole file, then fill in the two blanks: the namespace and the Deployment name of Prometheus. Find them on node2 with `kubectl get deploy -A`.

**`lab-api/app/ops_services.py`**

```python
"""What the ops console may touch. ops.py acts on these lists, and the live map links to SERVICES.

Adding a line here does nothing until k8s/ops/ops-rbac.yaml grants the same thing. Both have
to agree. Left out on purpose: pulse, because a Job there could read the Discord webhooks.
"""

# The name in the URL -> (namespace, deployment)
SERVICES = {
    "homepage": ("homepage", "homepage"),
    "kuma": ("kuma", "uptime-kuma"),
    "sandbox-web": ("sandbox", "web"),
    "headlamp": ("headlamp", "headlamp"),
    "grafana": ("monitoring", "grafana"),
    "prometheus": ("____", "____"),
    "map": ("map", "map-api"),
}

# Logs and events would give a drill answer away, so these only show a state and a button.
NO_DETAILS = {"sandbox-web"}

# The name in the URL -> (namespace, cronjob)
JOBS = {
    "triage": ("triage", "triage"),
    "scenario-run": ("sandbox", "scenario-run"),
    "scenario-reveal": ("sandbox", "scenario-reveal"),
    "scenario-reset": ("sandbox", "scenario-reset"),
}
```

## 1.3 You write 2: one node at a time

**Paste.** Replace the whole file, then fill in the three blanks in `may_cordon`.

| Blank | Question |
|---|---|
| 1 | The node you clicked must not block itself. Which comparison skips it? |
| 2 | A node is also out when it is not ready. Which key says so? Mind the `not` in front of it |
| 3 | The loop found no other node that is out. What is the answer? |

**`lab-api/app/ops.py`**

```python
"""Lab ops console: see what is wrong with an app, and a short list of things to do about it.

Runs from the lab-api image as its own Deployment (k8s/ops) with its own ServiceAccount.
Identity comes from a header that the Tailscale Ingress proxy sets. That header is only
trustworthy because k8s/ops/netpol.yaml lets nothing else in the cluster reach this pod.
"""

import json
import os
import time
from collections import deque
from datetime import UTC, datetime
from pathlib import Path
from typing import Annotated

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import FileResponse

from app.ops_services import JOBS, NO_DETAILS, SERVICES
from app.triage_core import redact

TIMEOUT_SECONDS = 10
LOG_LINES = 60
STARTED_BY_OPS = "lab/started-by=ops"

app = FastAPI(title="Lab ops", docs_url=None, redoc_url=None, openapi_url=None)
recent: deque[dict] = deque(maxlen=20)  # for the page. The pod log is the real record


# ---- Who is asking -----------------------------------------------------------------------------

def allowed_users() -> set[str]:
    # Empty or missing means nobody gets in.
    raw = os.environ.get("OPS_ALLOWED_USERS", "")
    return {u.strip().lower() for u in raw.split(",") if u.strip()}


def audit(user: str, action: str, target: str, result: str) -> None:
    entry = {"ts": datetime.now(UTC).isoformat(timespec="seconds"), "user": user,
             "action": action, "target": target, "result": result}
    print(json.dumps({"audit": True, **entry}), flush=True)
    recent.appendleft(entry)


def caller(request: Request, tailscale_user_login: Annotated[str | None, Header()] = None) -> str:
    user = (tailscale_user_login or "").strip().lower()
    if user not in allowed_users():
        audit(user or "none", request.method, request.url.path, "denied")
        raise HTTPException(403, f"not allowed: {user or 'no Tailscale identity'}")
    return user


Caller = Annotated[str, Depends(caller)]


def actor(request: Request, user: Caller, x_ops_action: Annotated[str | None, Header()] = None) -> str:
    # Another website open in the browser could POST here, and Tailscale would add a valid
    # identity. A custom header stops that: browsers will not send one cross-site without
    # permission, which this app never gives.
    if x_ops_action != "yes":
        audit(user, request.method, request.url.path, "denied: missing header")
        raise HTTPException(403, "missing X-Ops-Action header")
    return user


Actor = Annotated[str, Depends(actor)]


# ---- The cluster -------------------------------------------------------------------------------

def apis():
    # Built per call, so importing this module never needs a cluster.
    from kubernetes import client, config

    try:
        config.load_incluster_config()
    except config.ConfigException:
        config.load_kube_config()
    return client.CoreV1Api(), client.AppsV1Api(), client.BatchV1Api()


WAIT = {"_request_timeout": TIMEOUT_SECONDS}


def act(user: str, action: str, target: str, change):
    """Runs one change and writes one audit line, whether it worked or not."""
    try:
        result = change()
    except HTTPException as exc:
        audit(user, action, target, f"refused: {exc.detail}")
        raise
    except Exception as exc:
        audit(user, action, target, f"failed: {type(exc).__name__} {getattr(exc, 'status', '')}".strip())
        raise HTTPException(502, "the cluster refused or did not answer, see the audit log")
    audit(user, action, target, "ok")
    return result


def pick(allowed: dict, name: str) -> tuple[str, str]:
    if name not in allowed:
        raise HTTPException(404, f"{name} is not on the list")
    return allowed[name]


def why(exc: Exception) -> str:
    return {403: "no access", 404: "not installed"}.get(getattr(exc, "status", None), "unknown")


def list_nodes(core) -> list[dict]:
    nodes = [
        {"name": n.metadata.name,
         "ready": any(c.type == "Ready" and c.status == "True" for c in n.status.conditions or []),
         "cordoned": bool(n.spec.unschedulable)}
        for n in core.list_node(**WAIT).items
    ]
    return sorted(nodes, key=lambda n: n["name"])


def service_status(apps, name: str) -> dict:
    namespace, deployment = SERVICES[name]
    base = {"name": name, "namespace": namespace, "details": name not in NO_DETAILS}
    try:
        d = apps.read_namespaced_deployment(deployment, namespace, **WAIT)
    except Exception as exc:  # one unreadable service must not hide the others
        return {**base, "ready": 0, "want": 0, "settled": False, "problem": why(exc)}
    if name in NO_DETAILS:  # a count of pods can be a drill answer too
        return {**base, "ready": None, "want": None, "settled": True, "problem": None}
    want = d.spec.replicas or 0
    settled = (
        (d.status.observed_generation or 0) >= d.metadata.generation
        and (d.status.updated_replicas or 0) == want
        and (d.status.replicas or 0) == want
        and (d.status.available_replicas or 0) == want
    )
    return {**base, "ready": d.status.ready_replicas or 0, "want": want, "settled": settled, "problem": None}


def job_status(batch, name: str) -> dict:
    """The newest run that this console started. Other runs are on the live map."""
    namespace, cronjob = JOBS[name]
    try:
        runs = [j for j in batch.list_namespaced_job(namespace, label_selector=STARTED_BY_OPS, **WAIT).items
                if j.metadata.name.startswith(f"{cronjob}-ops-")]
    except Exception as exc:
        return {"name": name, "namespace": namespace, "state": why(exc)}
    if not runs:
        return {"name": name, "namespace": namespace, "state": "not started here"}
    last = max(runs, key=lambda j: j.metadata.name).status
    return {"name": name, "namespace": namespace,
            "state": "succeeded" if last.succeeded else "failed" if last.failed else "running"}


def pods_of(core, apps, name: str) -> list:
    namespace, deployment = SERVICES[name]
    labels = apps.read_namespaced_deployment(deployment, namespace, **WAIT).spec.selector.match_labels
    selector = ",".join(f"{k}={v}" for k, v in labels.items())
    return core.list_namespaced_pod(namespace, label_selector=selector, **WAIT).items


def pod_row(pod) -> dict:
    """One pod in plain words: where it is, and the reason if it is not ready."""
    containers = pod.status.container_statuses or []
    reasons = [c.state.waiting.reason for c in containers if c.state and c.state.waiting]
    return {
        "name": pod.metadata.name,
        "node": pod.spec.node_name or "no node yet",
        "ready": bool(containers) and all(c.ready for c in containers),
        "restarts": sum(c.restart_count for c in containers),
        "reason": reasons[0] if reasons else pod.status.phase,
    }


def may_cordon(nodes: list[dict], name: str) -> tuple[bool, str]:
    """Only one node at a time. etcd needs two of the three, and moved apps need room."""
    for n in nodes:
        if n["name"] ____ name and (n["cordoned"] or not n[____]):
            return False, f"{n['name']} is already out"
    return ____, ""


# ---- Reading -----------------------------------------------------------------------------------

@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


@app.get("/status")
def status(user: Caller) -> dict:
    try:
        core, apps, batch = apis()
        nodes = list_nodes(core)
    except Exception as exc:
        raise HTTPException(503, f"cluster unreachable: {type(exc).__name__}")
    return {"user": user, "nodes": nodes, "recent": list(recent),
            "services": [service_status(apps, name) for name in SERVICES],
            "jobs": [job_status(batch, name) for name in JOBS]}


def last_seen(event):
    return event.last_timestamp or event.event_time or event.metadata.creation_timestamp


@app.get("/details/{service}")
def details(service: str, user: Caller) -> dict:
    """Pods, events and logs of one app. Logs can hold secrets, so they are redacted."""
    namespace, deployment = pick(SERVICES, service)
    if service in NO_DETAILS:
        raise HTTPException(403, "hidden, because it would give a drill answer away")
    try:
        core, apps, _batch = apis()
        pods = pods_of(core, apps, service)
        events = [e for e in core.list_namespaced_event(namespace, **WAIT).items
                  if (e.involved_object.name or "").startswith(deployment)]
    except Exception as exc:
        raise HTTPException(503, f"could not read {service}: {why(exc)}")

    logs = []
    for pod in pods:
        for container in pod.spec.containers:
            try:
                text = core.read_namespaced_pod_log(pod.metadata.name, namespace, container=container.name,
                                                    tail_lines=LOG_LINES, **WAIT)
            except Exception as exc:  # a container that never started has no log
                text = f"no log: {why(exc)}"
            logs.append({"pod": pod.metadata.name, "container": container.name, "text": redact(text or "empty")})
    events.sort(key=last_seen, reverse=True)
    return {
        "name": service,
        "pods": [pod_row(p) for p in pods],
        "events": [{"at": last_seen(e), "type": e.type, "reason": e.reason, "message": redact(e.message or "")}
                   for e in events[:10]],
        "logs": logs,
    }


# ---- Doing -------------------------------------------------------------------------------------

@app.post("/restart/{service}")
def restart(service: str, user: Actor) -> dict:
    """Evicts the pods, and the Deployment starts new ones. Cannot change anything else."""
    def change():
        from kubernetes import client

        namespace, _ = pick(SERVICES, service)
        core, apps, _batch = apis()
        names = [p.metadata.name for p in pods_of(core, apps, service)]
        for name in names:
            body = client.V1Eviction(metadata=client.V1ObjectMeta(name=name, namespace=namespace))
            core.create_namespaced_pod_eviction(name, namespace, body, **WAIT)
        return names

    return {"ok": True, "evicted": act(user, "restart", service, change)}


@app.post("/nodes/{node}/{action}")
def node_action(node: str, action: str, user: Actor) -> dict:
    """cordon: no new pods here. uncordon: open again. Running pods stay where they are."""
    def change():
        if action not in ("cordon", "uncordon"):
            raise HTTPException(404, f"{action} is not on the list")
        core, _apps, _batch = apis()
        nodes = list_nodes(core)
        if node not in [n["name"] for n in nodes]:
            raise HTTPException(404, f"{node} is not a node")
        if action == "cordon":
            ok, reason = may_cordon(nodes, node)
            if not ok:
                raise HTTPException(409, reason)
        core.patch_node(node, {"spec": {"unschedulable": action == "cordon"}}, **WAIT)

    act(user, action, node, change)
    return {"ok": True}


@app.post("/jobs/{job}/run")
def run_job(job: str, user: Actor) -> dict:
    """The same as `kubectl create job --from=cronjob/...`, for the few jobs on the list."""
    def change():
        from kubernetes import client

        namespace, cronjob = pick(JOBS, job)
        _core, _apps, batch = apis()
        if job_status(batch, job)["state"] == "running":
            raise HTTPException(409, f"{job} is still running")
        source = batch.read_namespaced_cron_job(cronjob, namespace, **WAIT)
        name = f"{cronjob}-ops-{int(time.time())}"
        batch.create_namespaced_job(namespace, client.V1Job(
            metadata=client.V1ObjectMeta(
                name=name, labels=dict([STARTED_BY_OPS.split("=")]),
                annotations={"cronjob.kubernetes.io/instantiate": "manual"},
                # Owned by the CronJob, so its history limits clean this up too.
                owner_references=[client.V1OwnerReference(
                    api_version="batch/v1", kind="CronJob", name=cronjob, uid=source.metadata.uid, controller=True)]),
            spec=source.spec.job_template.spec), **WAIT)
        return name

    return {"ok": True, "job": act(user, "run job", job, change)}


# ---- The page ----------------------------------------------------------------------------------

HERE = Path(__file__).parent
PAGE_FILES = {
    "/": HERE / "ops_page" / "ops_page.html",
    "/ops_page.css": HERE / "ops_page" / "ops_page.css",
    "/ops_page.js": HERE / "ops_page" / "ops_page.js",
    "/colors.css": HERE / "map_page" / "map_page.css",  # the same colors as the live map
}
PAGE_HEADERS = {"Cache-Control": "no-cache", "Content-Security-Policy": "default-src 'self'"}


def page(request: Request, user: Caller) -> FileResponse:
    return FileResponse(PAGE_FILES[request.url.path], headers=PAGE_HEADERS)


for path in PAGE_FILES:
    app.get(path)(page)
```

- `act` writes the audit line for every action. Why is that better than one `audit(...)` call in each function?
- Why does `run_job` set an owner on the Job?
- `restart` never mentions a new pod. Who starts it?

## 1.4 The page

It moves from one file to a folder, like the map. Remove the old one and paste four new files:

```powershell
git rm app/ops.html
```

**`lab-api/app/ops_page/ops_page.html`**

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Wake Lab ops</title>
  <link rel="stylesheet" href="/colors.css">
  <link rel="stylesheet" href="/ops_page.css">
  <script src="/ops_page.js" defer></script>
</head>
<body>
  <header>
    <h1>Wake Lab ops</h1>
    <p id="message" role="status">Loading</p>
    <nav aria-label="Pages"><a href="https://maps.tail1e129f.ts.net">Live map &#8599;</a></nav>
  </header>
  <main>
    <div id="lists">
      <section><h2>Nodes</h2><ul id="nodes"></ul></section>
      <section><h2>Apps</h2><ul id="services"></ul></section>
      <section><h2>Jobs</h2><ul id="jobs"></ul></section>
    </div>
    <div id="side">
      <section id="details"><h2>Details</h2><p>Click the name of an app to see its pods, events and logs.</p></section>
      <section><h2>Last actions</h2><ul id="recent"></ul></section>
    </div>
  </main>
</body>
</html>
```

**`lab-api/app/ops_page/ops_page.css`**

```css
/* Only the layout. The colors and the header come from the live map's CSS. */
main { display: grid; grid-template-columns: minmax(0, 5fr) minmax(0, 6fr); gap: 24px 32px; margin-top: 20px; align-items: start; }
@media (max-width: 900px) { main { grid-template-columns: minmax(0, 1fr); } }
#lists, #side { display: grid; gap: 24px; }
section h2 { margin-bottom: 10px; }
#message { color: var(--muted); }
#message.bad { color: var(--down); }

#lists ul { display: grid; gap: 6px; }
#lists li { display: flex; align-items: center; gap: 12px; padding: 8px 8px 8px 14px; background: var(--panel); border-radius: 3px; }
#lists li.picked { outline: 2px solid var(--accent); }
.what { flex: 1; min-width: 0; }
.what button { padding: 0; border: 0; background: none; color: inherit; font: inherit; font-weight: 600; text-align: left; text-decoration: underline; text-underline-offset: 3px; cursor: pointer; }
.what strong { font-weight: 600; }
.what small { display: block; color: var(--muted); font-size: 13.5px; }
.good { color: var(--muted); }
.warn { color: var(--warn); }
.bad { color: var(--down); }
.act { min-width: 96px; min-height: 40px; padding: 0 14px; border: 0; border-radius: 2px; background: var(--rule); color: var(--text); font: inherit; cursor: pointer; }
.act:hover:enabled { background: var(--accent); color: var(--on-accent); }
.act:disabled { opacity: 0.45; cursor: default; }

#details, #side section { padding: 20px 22px; background: var(--panel); border-radius: 3px; }
#details h3 { margin: 18px 0 6px; font-size: 15px; }
#details p, #recent { color: var(--muted); }
#details li { padding: 4px 0; }
#recent { display: grid; gap: 4px; font-size: 14px; }
pre { max-height: 320px; margin: 0; padding: 12px; overflow: auto; background: var(--bg); font: 13px/1.5 Consolas, ui-monospace, monospace; white-space: pre-wrap; overflow-wrap: anywhere; }
```

**`lab-api/app/ops_page/ops_page.js`**

```javascript
"use strict";
// Every action asks first, then sends one POST. Text goes in with textContent, never as HTML.

const REFRESH_MS = 5000;
const $ = (id) => document.getElementById(id);
let shown = null; // the app in the details box

function say(text, bad = false) {
  $("message").textContent = text;
  $("message").className = bad ? "bad" : "";
}

function element(tag, text, className) {
  const el = document.createElement(tag);
  if (text) el.textContent = text;
  if (className) el.className = className;
  return el;
}

async function call(path, method = "GET") {
  const headers = method === "POST" ? { "X-Ops-Action": "yes" } : {};
  const response = await fetch(path, { method, headers, cache: "no-store" });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(body.detail || `HTTP ${response.status}`);
  return body;
}

// One line in a list: a name, a state, and at most one button.
function line(id, name, state, className, button, onName) {
  const li = element("li");
  if (location.hash === `#${id}`) li.classList.add("picked"); // the live map links here
  const what = element("div", "", "what");
  const title = onName ? element("button", name) : element("strong", name);
  if (onName) title.addEventListener("click", onName);
  what.append(title, element("small", state, className));
  li.append(what);
  if (button) li.append(button);
  return li;
}

function action(label, path, question, enabled = true) {
  const button = element("button", label, "act");
  button.disabled = !enabled;
  button.addEventListener("click", async () => {
    if (!confirm(question)) return;
    button.disabled = true;
    try {
      await call(path, "POST");
      await refresh();
    } catch (error) {
      say(`Refused: ${error.message}`, true);
    }
  });
  return button;
}

function nodeLine(n) {
  const button = n.cordoned
    ? action("Uncordon", `/nodes/${n.name}/uncordon`, `Let new pods start on ${n.name} again?`)
    : action("Cordon", `/nodes/${n.name}/cordon`, `Stop new pods from starting on ${n.name}? Running pods stay.`, n.ready);
  const state = !n.ready ? "not ready" : n.cordoned ? "cordoned" : "ready";
  return line(n.name, n.name, state, !n.ready ? "bad" : n.cordoned ? "warn" : "good", button);
}

function serviceLine(s) {
  const counts = s.details ? `${s.ready} of ${s.want} ready${s.settled ? "" : ", changing"}` : "state hidden for the drills";
  const state = s.problem || counts;
  const className = s.problem || s.ready === 0 ? "bad" : s.settled ? "good" : "warn";
  const button = action("Restart", `/restart/${s.name}`, `Restart ${s.name}? It is away for a moment.`, !s.problem && s.want !== 0);
  return line(s.name, s.name, state, className, button, s.details ? () => showDetails(s.name) : null);
}

function jobLine(j) {
  const className = j.state === "failed" ? "bad" : j.state === "running" ? "warn" : "good";
  return line(j.name, j.name, j.state, className, action("Run", `/jobs/${j.name}/run`, `Start ${j.name} now?`, j.state !== "running"));
}

const clock = (iso) => new Date(iso).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

async function showDetails(name) {
  shown = name;
  const box = $("details");
  box.replaceChildren(element("h2", name), element("p", "Loading"));
  let data;
  try {
    data = await call(`/details/${name}`);
  } catch (error) {
    box.replaceChildren(element("h2", name), element("p", error.message, "bad"));
    return;
  }
  if (shown !== name) return; // you clicked another app in the meantime
  const pods = element("ul");
  for (const p of data.pods) {
    pods.append(element("li", `${p.name} on ${p.node}, ${p.ready ? "ready" : p.reason}, ${p.restarts} restarts`, p.ready ? "good" : "bad"));
  }
  const events = element("ul");
  for (const e of data.events) events.append(element("li", `${clock(e.at)}  ${e.reason}: ${e.message}`, e.type === "Warning" ? "warn" : "good"));
  box.replaceChildren(
    element("h2", name), element("h3", "Pods"), pods.children.length ? pods : element("p", "No pods"),
    element("h3", "Events, last hour"), events.children.length ? events : element("p", "Nothing happened"),
    ...data.logs.flatMap((l) => [element("h3", `Log of ${l.container}`), element("pre", l.text)]),
  );
}

async function refresh() {
  try {
    const data = await call("/status");
    // Don't replace a button while the keyboard is on it.
    if (!document.querySelector("#lists :focus-visible")) {
      $("nodes").replaceChildren(...data.nodes.map(nodeLine));
      $("services").replaceChildren(...data.services.map(serviceLine));
      $("jobs").replaceChildren(...data.jobs.map(jobLine));
    }
    $("recent").replaceChildren(...data.recent.map((r) => element("li", `${clock(r.ts)}  ${r.action} ${r.target}: ${r.result}`)));
    say(`Updated ${new Date().toLocaleTimeString()} as ${data.user}`);
  } catch (error) {
    say(`Old data: ${error.message}`, true);
  }
}

// The live map remembers its colors per address, so this page always starts in Forged steel.
refresh().then(() => {
  const asked = location.hash.slice(1);
  const known = [...document.querySelectorAll("#services .what button")].some((b) => b.textContent === asked);
  if (known) showDetails(asked);
});
setInterval(refresh, REFRESH_MS);
```

**`lab-api/preview_ops.py`**

```python
"""See the ops page on your PC with a made-up cluster. Not part of the image.

Usage, from the lab-api folder: python preview_ops.py
Then open http://localhost:8001. The buttons work, but only on the made-up cluster.
"""

from datetime import UTC, datetime, timedelta
from types import SimpleNamespace as Thing

import uvicorn

from app import ops

NODES = {"pi-node1": False, "pi-node2": False, "pi-node3": False}  # name -> cordoned
PODS = {name: 1 for name in ops.SERVICES}                          # app -> how often it was restarted
JOBS = []


class Core:
    def list_node(self, **_):
        ready = [Thing(type="Ready", status="True")]
        return Thing(items=[Thing(metadata=Thing(name=n), spec=Thing(unschedulable=c), status=Thing(conditions=ready))
                            for n, c in NODES.items()])

    def patch_node(self, name, body, **_):
        NODES[name] = body["spec"]["unschedulable"]

    def list_namespaced_pod(self, namespace, label_selector, **_):
        app = label_selector.removeprefix("app=")
        broken = app == "grafana" and PODS[app] == 1  # broken until you restart it
        state = Thing(waiting=Thing(reason="CrashLoopBackOff") if broken else None)
        return Thing(items=[Thing(
            metadata=Thing(name=f"{app}-7d9f8c6b5-{PODS[app]}"),
            spec=Thing(node_name="pi-node2", containers=[Thing(name=app)]),
            status=Thing(phase="Running", container_statuses=[Thing(state=state, ready=not broken, restart_count=7 if broken else 0)]))])

    def create_namespaced_pod_eviction(self, name, namespace, body, **_):
        PODS[name.removesuffix(f"-7d9f8c6b5-{name[-1]}")] += 1

    def list_namespaced_event(self, namespace, **_):
        if namespace != "monitoring":
            return Thing(items=[])
        return Thing(items=[Thing(involved_object=Thing(name="grafana-7d9f8c6b5-1"), last_timestamp=datetime.now(UTC) - timedelta(minutes=3),
                                  type="Warning", reason="BackOff", message="Back-off restarting failed container")])

    def read_namespaced_pod_log(self, name, namespace, container, tail_lines, **_):
        return f"level=info msg=\"starting {container}\"\nlevel=error msg=\"database is locked\"\npassword=hunter2\n"


class Apps:
    def read_namespaced_deployment(self, name, namespace, **_):
        app = next(k for k, v in ops.SERVICES.items() if v == (namespace, name))
        up = 0 if app == "grafana" and PODS[app] == 1 else 1
        return Thing(metadata=Thing(generation=1), spec=Thing(replicas=1, selector=Thing(match_labels={"app": app})),
                     status=Thing(observed_generation=1, updated_replicas=1, replicas=1, available_replicas=up, ready_replicas=up))


class Batch:
    def list_namespaced_job(self, namespace, label_selector, **_):
        return Thing(items=[j for j in JOBS if j.namespace == namespace])

    def read_namespaced_cron_job(self, name, namespace, **_):
        return Thing(metadata=Thing(uid="made-up"), spec=Thing(job_template=Thing(spec=None)))

    def create_namespaced_job(self, namespace, job, **_):
        JOBS.append(Thing(namespace=namespace, metadata=job.metadata, status=Thing(succeeded=1, failed=None)))


if __name__ == "__main__":
    ops.apis = lambda: (Core(), Apps(), Batch())
    ops.app.dependency_overrides[ops.caller] = lambda: "you@example.com"  # no Tailscale on this address
    uvicorn.run(ops.app, host="127.0.0.1", port=8001, log_level="warning")
```

- Logs can contain anything, even HTML. Which function in `ops_page.js` makes sure that the browser never runs it?

## 1.5 Look at it

```powershell
python preview_ops.py
```

Open `http://localhost:8001`.

**Predict:** you cordon pi-node1, then pi-node2. What happens?

**Expect:**

- Steel colors, with Nodes, Apps and Jobs. `grafana` is red: 0 of 1 ready.
- Click the name `grafana`: `CrashLoopBackOff`, one yellow event, and a log where the password says `[REDACTED]`.
- **Restart** it, and it turns ready. The action shows up under Last actions.
- The second cordon is refused: `pi-node1 is already out`. **Uncordon** pi-node1 again.
- `sandbox-web` has no link, and says `state hidden for the drills`.

**Ctrl+C** and commit:

```powershell
cd ..
git add docs/ops/build-2-more-actions.md
git add lab-api/app/ops_services.py
git add lab-api/app/ops.py
git add lab-api/app/ops_page/ops_page.html
git add lab-api/app/ops_page/ops_page.css
git add lab-api/app/ops_page/ops_page.js
git add lab-api/preview_ops.py
git status --short
git commit -m "Ops v2: details, cordon and jobs on a new page"
```

Skip the first `git add` if the guide is already in `main`. The old tests fail right now, because they test the old restart. The next session replaces them.

**Session 1 done:** the new page, without any risk to the lab.

---

# Session 2: the rights, and shipping it

Open PowerShell in the repo folder, run the `Activate.ps1` line from 1.1 and `cd lab-api`.

## 2.1 Tests

**Paste.** New file. The class `ListsAndPermissionsAgree` compares your list of apps with the YAML from 2.2, so they can't drift apart.

**`lab-api/tests/test_ops.py`**

```python
"""The ops console: who gets in, what it refuses, and that it does nothing else. No cluster needed."""

import os
import re
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import yaml
from fastapi import HTTPException

from app import ops
from app.ops_services import JOBS, NO_DETAILS, SERVICES

REQUEST = SimpleNamespace(method="POST", url=SimpleNamespace(path="/restart/kuma"))
ME = "me@example.com"
RBAC = Path(__file__).resolve().parents[2] / "k8s" / "ops" / "ops-rbac.yaml"


def node(name, ready=True, cordoned=False):
    return {"name": name, "ready": ready, "cordoned": cordoned}


def fake_pod(name="kuma-1", waiting=None, ready=True):
    state = SimpleNamespace(waiting=SimpleNamespace(reason=waiting) if waiting else None)
    return SimpleNamespace(
        metadata=SimpleNamespace(name=name), spec=SimpleNamespace(node_name="pi-node2", containers=[]),
        status=SimpleNamespace(phase="Running", container_statuses=[SimpleNamespace(state=state, ready=ready, restart_count=2)]))


class Base(unittest.TestCase):
    def setUp(self):
        self.core, self.apps, self.batch = MagicMock(), MagicMock(), MagicMock()
        for target, value in (("app.ops.apis", MagicMock(return_value=(self.core, self.apps, self.batch))),
                              ("app.ops.audit", MagicMock())):
            patcher = patch(target, value)
            setattr(self, target.rsplit(".", 1)[1], patcher.start())
            self.addCleanup(patcher.stop)

    def assert_refused(self, code, func, *args):
        with self.assertRaises(HTTPException) as caught:
            func(*args)
        self.assertEqual(caught.exception.status_code, code)


class WhoGetsIn(Base):
    def test_empty_allowlist_refuses_everyone(self):
        with patch.dict(os.environ, {"OPS_ALLOWED_USERS": ""}):
            self.assert_refused(403, ops.caller, REQUEST, ME)
            self.assert_refused(403, ops.caller, REQUEST, None)

    def test_only_listed_users_get_in(self):
        with patch.dict(os.environ, {"OPS_ALLOWED_USERS": ME}):
            self.assertEqual(ops.caller(REQUEST, "Me@Example.com"), ME)
            self.assert_refused(403, ops.caller, REQUEST, "friend@example.com")

    def test_a_post_needs_the_extra_header(self):
        self.assert_refused(403, ops.actor, REQUEST, ME, None)
        self.assertEqual(ops.actor(REQUEST, ME, "yes"), ME)

    def test_every_route_but_healthz_asks_who_you_are(self):
        def asks(dependant):
            return dependant.call is ops.caller or any(asks(d) for d in dependant.dependencies)
        for route in ops.app.routes:
            if hasattr(route, "dependant") and route.path != "/healthz":
                self.assertTrue(asks(route.dependant), route.path)


class Restart(Base):
    def test_evicts_only_the_pods_of_that_app(self):
        self.core.list_namespaced_pod.return_value.items = [fake_pod("a"), fake_pod("b")]
        self.assertEqual(ops.restart("kuma", ME)["evicted"], ["a", "b"])
        self.assertEqual([c.args[:2] for c in self.core.create_namespaced_pod_eviction.call_args_list], [("a", "kuma"), ("b", "kuma")])
        self.audit.assert_called_once_with(ME, "restart", "kuma", "ok")

    def test_an_app_that_is_not_listed_never_reaches_the_cluster(self):
        self.assert_refused(404, ops.restart, "lab-api", ME)
        self.apis.assert_not_called()
        self.assertIn("refused", self.audit.call_args.args[3])


class Nodes(Base):
    def test_one_node_at_a_time(self):
        self.assertEqual(ops.may_cordon([node("a"), node("b"), node("c")], "a"), (True, ""))
        self.assertFalse(ops.may_cordon([node("a"), node("b", cordoned=True), node("c")], "a")[0])
        self.assertFalse(ops.may_cordon([node("a"), node("b", ready=False), node("c")], "a")[0])

    def test_the_node_itself_does_not_count(self):
        self.assertTrue(ops.may_cordon([node("a", cordoned=True), node("b"), node("c")], "a")[0])

    def test_a_refused_cordon_changes_nothing(self):
        with patch("app.ops.list_nodes", return_value=[node("a"), node("b", cordoned=True)]):
            self.assert_refused(409, ops.node_action, "a", "cordon", ME)
        self.core.patch_node.assert_not_called()

    def test_only_cordon_and_uncordon_exist(self):
        self.assert_refused(404, ops.node_action, "a", "drain", ME)


class Jobs(Base):
    def test_a_running_job_is_not_started_twice(self):
        with patch("app.ops.job_status", return_value={"state": "running"}):
            self.assert_refused(409, ops.run_job, "triage", ME)
        self.batch.create_namespaced_job.assert_not_called()


class Details(Base):
    def test_the_sandbox_shows_no_details(self):
        self.assert_refused(403, ops.details, "sandbox-web", ME)
        self.apis.assert_not_called()

    def test_the_sandbox_shows_no_counts(self):
        apps = MagicMock()
        self.assertIsNone(ops.service_status(apps, "sandbox-web")["ready"])

    def test_pod_row_gives_the_reason(self):
        self.assertEqual(ops.pod_row(fake_pod(waiting="ImagePullBackOff", ready=False)), {
            "name": "kuma-1", "node": "pi-node2", "ready": False, "restarts": 2, "reason": "ImagePullBackOff"})
        self.assertTrue(ops.pod_row(fake_pod())["ready"])

    def test_one_unreadable_app_does_not_hide_the_others(self):
        self.apps.read_namespaced_deployment.side_effect = RuntimeError("boom")
        self.assertEqual(ops.service_status(self.apps, "kuma")["problem"], "unknown")


class ListsAndPermissionsAgree(unittest.TestCase):
    """ops_services.py says what the app wants, ops-rbac.yaml says what the cluster allows."""

    def setUp(self):
        docs = [d for d in yaml.safe_load_all(RBAC.read_text(encoding="utf-8")) if d]
        self.bound = {}
        for d in docs:
            if d["kind"] == "RoleBinding":
                self.bound.setdefault(d["roleRef"]["name"], set()).add(d["metadata"]["namespace"])
        self.rules = {d["metadata"]["name"]: d["rules"] for d in docs if d["kind"] == "ClusterRole"}

    def test_every_app_has_a_binding(self):
        full = {ns for name, (ns, _) in SERVICES.items() if name not in NO_DETAILS}
        self.assertEqual(self.bound["ops-app"], full)
        self.assertEqual(self.bound["ops-drill"], {SERVICES[n][0] for n in NO_DETAILS})

    def test_every_job_has_a_binding(self):
        self.assertEqual(self.bound["ops-job"], {ns for ns, _ in JOBS.values()})

    def test_nothing_can_change_an_app_or_read_a_secret(self):
        for name, rules in self.rules.items():
            for rule in rules:
                self.assertNotIn("secrets", rule["resources"], name)
                self.assertNotIn("*", rule["resources"] + rule["verbs"], name)
                if "deployments" in rule["resources"]:
                    self.assertEqual(rule["verbs"], ["get"], name)
                if "patch" in rule["verbs"]:
                    self.assertEqual((rule["resources"], len(rule["resourceNames"])), (["nodes"], 3), name)


class Page(unittest.TestCase):
    def test_every_linked_file_exists_and_is_served(self):
        for file in ops.PAGE_FILES.values():
            self.assertTrue(file.is_file(), file)
        html = ops.PAGE_FILES["/"].read_text(encoding="utf-8")
        for link in re.findall(r'(?:href|src)="(/[^"]*)"', html):
            self.assertIn(link, ops.PAGE_FILES)

    def test_no_html_is_built_from_data(self):
        script = ops.PAGE_FILES["/ops_page.js"].read_text(encoding="utf-8")
        for word in ("innerHTML", "insertAdjacentHTML"):
            self.assertNotIn(word, script)


if __name__ == "__main__":
    unittest.main()
```

**`lab-api/tests/test_apps.py`**: replace the whole file. The Ops tests moved out of it.

```python
"""Imports the real web app, so a typo in main.py fails the pull request. ops.py has test_ops.py."""

import os
import unittest

import app.main


class MainTest(unittest.TestCase):
    def test_healthz(self):
        self.assertEqual(app.main.healthz(), {"ok": True})

    def test_version_is_not_typed_in_the_code(self):
        # The workflow puts the real one in the image. Outside an image it is "dev".
        self.assertEqual(app.main.app.version, os.environ.get("LAB_API_VERSION", "dev"))


if __name__ == "__main__":
    unittest.main()
```

**`lab-api/tests/test_places.py`**: Grafana now has a restart button, so this test needs another example. In `test_ops_name`, replace the last two lines with:

```python
        items = result([("kuma", "uptime-kuma"), ("pulse", "lab-api")], None, names)
        self.assertEqual({i["name"]: i["ops"] for i in items}, {"uptime-kuma": "kuma", "lab-api": None})
```

## 2.2 You write 3: the ClusterRole

**Paste.** Replace the whole file, then fill in the four blanks in `ops-app`.

| Blank | Question |
|---|---|
| 1 | Ops reads one Deployment by its name. Which verb is that? Nothing that changes it |
| 2 | It asks for all pods and events in the namespace. Which verb? |
| 3 | A log is not a pod, but a part of one. How do you write the log of a pod as a resource? |
| 4 | An eviction is something new that you send to the pod. Which verb? |

**`k8s/ops/ops-rbac.yaml`**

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
# Nodes: read all, and cordon these three. Patch can also change labels and taints on them.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ops-api-read
rules:
  - apiGroups: [""]
    resources: [nodes]
    verbs: [get, list]
  - apiGroups: [""]
    resources: [nodes]
    resourceNames: [pi-node1, pi-node2, pi-node3]
    verbs: [patch]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: ops-api-read
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-api-read }
subjects:
  - { kind: ServiceAccount, name: ops-api, namespace: ops }
---
# The three ClusterRoles below give nothing by themselves. Each RoleBinding further down
# hands one of them out in one namespace.
#
# ops-app: see what is wrong with an app, and restart it by evicting its pods.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ops-app
rules:
  - apiGroups: [apps]
    resources: [deployments]
    verbs: [____]
  - apiGroups: [""]
    resources: [pods, events]
    verbs: [____]
  - apiGroups: [""]
    resources: [____]
    verbs: [get]
  - apiGroups: [""]
    resources: [pods/eviction]
    verbs: [____]
---
# ops-drill: the same without logs and events, so a drill stays a drill.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ops-drill
rules:
  - apiGroups: [apps]
    resources: [deployments]
    verbs: [get]
  - apiGroups: [""]
    resources: [pods]
    verbs: [list]
  - apiGroups: [""]
    resources: [pods/eviction]
    verbs: [create]
---
# ops-job: start a CronJob by hand. Whoever may create Jobs in a namespace can read every
# Secret in it, so think before adding a namespace. Never pulse.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: ops-job
rules:
  - apiGroups: [batch]
    resources: [cronjobs]
    verbs: [get]
  - apiGroups: [batch]
    resources: [jobs]
    verbs: [list, create]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-app, namespace: homepage }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-app }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-app, namespace: kuma }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-app }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-app, namespace: headlamp }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-app }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-app, namespace: monitoring }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-app }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-app, namespace: map }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-app }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-drill, namespace: sandbox }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-drill }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-job, namespace: sandbox }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-job }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: ops-job, namespace: triage }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: ops-job }
subjects: [{ kind: ServiceAccount, name: ops-api, namespace: ops }]
```

- A RoleBinding can point at a ClusterRole. How far do the rights reach then?
- `ops-api-read` lists three node names for `patch`, but not for `list`. Why not?

**`k8s/ops/apply.sh`**: replace the line that starts with `kubectl get ns` with:

```bash
kubectl get ns homepage kuma sandbox headlamp monitoring map triage >/dev/null
```

```powershell
python -m unittest discover -s tests -t .
cd ..
```

**Expect:** a failed test while a `____` is left, then `Ran 106 tests ... OK` (117 with the extra map pages).

## 2.3 The version

**Which version?** Look at what the registry has (node2):

```bash
IMG=wakethelight/lab-api
TOKEN=$(curl -s "https://ghcr.io/token?scope=repository:$IMG:pull" | grep -o '"token":"[^"]*"' | cut -d'"' -f4)
curl -s -H "Authorization: Bearer $TOKEN" "https://ghcr.io/v2/$IMG/tags/list?n=1000" | tr ',' '\n' | grep '"0\.'
```

**Expect:** the highest one matches `newTag` on `main`. Yours is the next number. Below it is written as `0.1.NN`.

**`k8s/lab-api-image/kustomization.yaml`**: change the last line (PC, from the repo root):

```yaml
    newTag: "0.1.NN"
```

**Only if Week 6 is still ahead of you:** its two planned numbers move up one. Set `$new` to the last part of your number, and run this **once**:

```powershell
$new = 12   # your number, for example 12 for 0.1.12
$path = Join-Path (Get-Location) "docs\week-06.md"
$text = [IO.File]::ReadAllText($path)
$text = $text.Replace("0.1.$($new + 1)", "0.1.$($new + 2)").Replace("0.1.$new", "0.1.$($new + 1)")
$text = $text.Replace("0.1.$($new - 1) before you start", "0.1.$new before you start").Replace("same as 0.1.$($new - 1)", "same as 0.1.$new")
[IO.File]::WriteAllText($path, $text)
git diff --stat docs/week-06.md
```

**Expect:** 10 lines changed. Any other number: run `git restore docs/week-06.md` and check `$new`.

```powershell
python scripts\check_lab_api_version.py origin/main
git grep -n --untracked "____" -- k8s lab-api
```

**Expect:** `OK`, with your number, and nothing from the second line.

## 2.4 Pull request (PC)

Your ADR has to be written by now.

```powershell
git add docs/adr/0012-ops-console-actions.md
git add lab-api/tests/test_ops.py
git add lab-api/tests/test_apps.py
git add lab-api/tests/test_places.py
git add k8s/ops/ops-rbac.yaml
git add k8s/ops/apply.sh
git add k8s/lab-api-image/kustomization.yaml
git add docs/week-06.md
git status --short
git commit -m "Ops v2: narrower rights, new lab-api version"
git push -u origin lab/ops-v2
gh pr create --fill
gh pr checks --watch
```

**Predict:** `versions` and `test` are green, `image` is skipped. Then:

```powershell
gh pr merge --squash --delete-branch
gh run watch
```

Pick the `lab-api` run on `main`, and **wait for `image` to go green.**

## 2.5 Deploy (node2)

```bash
cd ~/homelab-wake1 && git pull   # or wherever your clone is
for app in pulse ops map triage; do bash k8s/$app/apply.sh --release || break; done
```

**Expect:** four times `releasing ... -> ...` with your number at the end.

## 2.6 Take the old rights away (node2). Don't skip this

`kubectl apply` adds and changes. It never removes what is no longer in the file, so the old right to patch is still there.

```bash
SA=system:serviceaccount:ops:ops-api
for ns in homepage kuma sandbox; do kubectl auth can-i patch deployments -n $ns --as=$SA; done
```

**Predict:** yes or no? **Expect:** three times `yes`. Remove them:

```bash
for ns in homepage kuma sandbox; do kubectl -n $ns delete rolebinding,role ops-api-deploy; done
```

Now check everything:

```bash
can() { printf '%-52s %s\n' "$*" "$(kubectl auth can-i "$@" --as=$SA 2>/dev/null)"; }
can patch deployments -n homepage
can create pods --subresource=eviction -n homepage
can get pods --subresource=log -n monitoring
can get pods --subresource=log -n sandbox
can create jobs -n triage
can create jobs -n pulse
can get secrets -n headlamp
can patch node/pi-node1
can delete pods -n kuma
```

**Expect,** from top to bottom: no, yes, yes, **no**, yes, **no**, no, yes, no.

**Session 2 done:** Ops can do more, with less power than before.

---

# Session 3: use it

## 3.1 The real page

Open `https://ops.tail1e129f.ts.net`.

- Compare Apps with `kubectl get deploy -A`.
- Click `homepage`. Is anything in its log that should not be there? `redact` only knows common patterns such as `password=`, tokens and webhook addresses. **If you see a secret, tell me which kind, not the value.**
- **Run** `triage`. **Expect:** `running`, then `succeeded`, and the usual message in Discord. This one costs a few cents of Foundry at most.

## 3.2 Break it on purpose: an app that can't start

Grafana keeps its data on one node. **Predict:** what happens if that node is cordoned and you restart Grafana?

1. On the live map, click `grafana` and note its node.
2. In Ops, **Cordon** that node.
3. **Restart** `grafana`, then click its name.

**Expect:** the pod is `Pending` with `no node yet`, and an event `FailedScheduling`. It names the reasons: one node is unschedulable, and the others don't have the volume. Click the name again if the box is still old.

4. **Uncordon** the node. **Expect:** Grafana is ready again within a minute or two, without another restart.

You found and fixed it without a terminal. That is the "Done when" of J16.

## 3.3 Break it on purpose: Ops restarts what it depends on

**Restart** `map` in Ops with the live map open next to it. **Predict:** what does the map show for the next half minute? **Expect:** it says that it lost contact and keeps the old picture, then recovers by itself.

## 3.4 Read the audit log (node2)

```bash
kubectl -n ops logs deploy/ops-api | grep '"audit"'
```

**Expect:** a line for each action from today, with your name. Last actions on the page is a copy of the newest 20. Both are gone when the Ops pod is replaced.

## If something goes wrong

| You see | Likely cause | Do this |
|---|---|---|
| Every app says `no access` | The new RBAC is not applied | `kubectl -n homepage get rolebinding ops-app`. If it is missing, run `bash k8s/ops/apply.sh` |
| `the cluster refused or did not answer` | A right is missing, or a PodDisruptionBudget said no | The last audit line has the status: 403 is a right, 429 is the budget |
| One app says `not installed` | Another name in your cluster | `kubectl get deploy -A`, then fix `ops_services.py` |
| The page has no colors | The browser has the old page | Reload it |
| A cordon is refused, but no node looks cordoned | Another node is not ready | Look at Nodes. That is the rule doing its work |

**Rolling back:** put the old `newTag` back, merge, then `apply.sh --release`. The old page then shows everything, but its Restart buttons fail, because the right to patch is gone. That is the safe way round.

## Done when

- [ ] You fixed Grafana without a terminal
- [ ] `patch deployments` says `no` in all three namespaces
- [ ] The sandbox shows no logs, events or counts
- [ ] ADR 0012 has your own words
- [ ] All three pieces are your own

## Close out (PC)

- **`OVERFLOW.md`:** tick J16, and point it to `docs/ops/build-2-more-actions.md`.
- **`docs/ops/README.md`:** set part 2 to live, with the date and version.
- Lines for your log, if they fit:

```markdown
- Ops version 2 is live: details and logs of an app, cordon, and jobs by hand. It restarts by evicting pods, so it no longer needs the right to change a Deployment.
- `kubectl apply` never removes what I deleted from a file. I had to delete the old Roles myself.
- Permission to create a Job is permission to read every Secret in that namespace.
- A pod with local storage stays Pending when its node is cordoned. The event says why.
```

```powershell
git switch main
git pull
git switch -c lab/closeout-ops-v2
git add OVERFLOW.md docs/ops/README.md docs/learning/learning-week-05.md
git commit -m "Close out ops console version 2"
git push -u origin lab/closeout-ops-v2
gh pr create --fill
```

Change the log path if you write in another week's file. Then ask me to update `CLAUDE-CONTEXT.md`.

---

# Answers

Stop here if you have not tried yet.

## You write 1

**`lab-api/app/ops_services.py`**

```python
    "prometheus": ("monitoring", "prometheus-server"),
```

## You write 2

**`lab-api/app/ops.py`**

```python
def may_cordon(nodes: list[dict], name: str) -> tuple[bool, str]:
    """Only one node at a time. etcd needs two of the three, and moved apps need room."""
    for n in nodes:
        if n["name"] != name and (n["cordoned"] or not n["ready"]):
            return False, f"{n['name']} is already out"
    return True, ""
```

## You write 3

**`k8s/ops/ops-rbac.yaml`**

```yaml
  name: ops-app
rules:
  - apiGroups: [apps]
    resources: [deployments]
    verbs: [get]
  - apiGroups: [""]
    resources: [pods, events]
    verbs: [list]
  - apiGroups: [""]
    resources: [pods/log]
    verbs: [get]
  - apiGroups: [""]
    resources: [pods/eviction]
    verbs: [create]
```

## The questions

- **1.3, `act`:** nobody can forget it in a new action, and refused or failed actions are logged too.
- **1.3, the owner:** the CronJob then counts the Job as its own, and its history limits clean it up.
- **1.3, the new pod:** the Deployment's ReplicaSet. It wants one pod, sees none, and starts one.
- **1.4, logs:** `element` uses `textContent`. HTML in a log shows up as plain text.
- **1.5, second cordon:** refused. etcd needs two of your three nodes, and moved apps need a place to go.
- **2.2, how far:** only the namespace of the RoleBinding. The ClusterRole is then a template that you write once.
- **2.2, node names:** `list` asks for all nodes at once, without a name. A rule with `resourceNames` would not match that request.
- **2.6, yes or no:** yes, until you delete the old Roles.
- **3.2, the restart:** the new pod waits. Its data is on the cordoned node, and no other node has it.
