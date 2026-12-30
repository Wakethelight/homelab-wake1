# Live map, part 4: version 2 (OVERFLOW J14)

The map you picked on the canvas: every Pi is a platform with its own apps on it, one calm row of areas below, an info box for whatever you click, a bar with the state of the lab, and a page for the nodes. Forged steel by default, and one button switches to Cold iron.

- **Time:** five sessions of about an hour. Sessions 1 to 4 run on your PC with made-up data. Session 5 ships it.
- **Cost:** free. Nothing here talks to Azure.
- **Ships as:** lab-api **0.1.11**. Only Session 5 changes the version. Week 6 moves up one number again (step 5.2).
- **You write three pieces:** a Prometheus query (1.4), a Python function (1.3) and three lines of YAML (4.3). Answers are at the bottom.

| Session | You end with |
|---|---|
| 1. Where things run | The list says which node each app is on |
| 2. The new look | Steel colors, the bar and the clock |
| 3. The map | Platforms, tiles and the info box |
| 4. Nodes, lines and Ops | The Nodes page, and a button that jumps to Ops |
| 5. Ship it | The real lab on `https://maps.tail1e129f.ts.net` |

## What was tested, and what was not

- **Tested:** I followed this guide from a fresh copy of `main` (commit `e77b615`), with the blanks filled in. All 91 tests pass with your pinned packages. I looked at every page in Chrome at computer and phone width: healthy, with four problems, with 36 apps, and with Prometheus and Kuma silent.
- **Tested against a real Prometheus 3.16.0,** the version in your chart: every query, fed with metrics in the format of kube-state-metrics 2.21.0. That includes a failed leftover pod, a pod without a node, two copies on two nodes, and a sandbox pod that must not show up.
- **Not tested:** your own Prometheus (step 1.1 is for that), pods on your Pis, the image build, and Windows itself.

## Design

**Where does "which app is on which node" come from?**

| Option | Good | Bad |
|---|---|---|
| A. Give `map-reader` the right to list pods | Exact, and live | The page has no login, and pod details give sandbox answers away |
| B. Ask Prometheus, which gets it from kube-state-metrics | No new rights. The query itself leaves the sandbox out | Up to a minute behind |

I recommend **B**, and the steps build it. It keeps the promise in ADR 0009, so it needs no new ADR. Add a line there if you like.

**Two rules that keep it calm:**

- A platform never grows. Up to 6 apps, every name shows. Above that the blocks shrink, and names only show when you point at one, click it, or when it is in trouble.
- Lines only show for the thing you clicked.

**The map links to Ops, it never acts.** It has no login. Ops checks who you are and logs what you do. Both read the same short list of apps, so the button only shows where Ops can really do something.

**Not in this part:** the Jobs, Connections and Azure pages from the mockup. The List page keeps showing all of that. The two Azure boxes in the bar say "not connected yet" until J11.

---

# Session 1: where things run

## 1.1 Does Prometheus know? (node2)

If the data is not there, the code cannot help.

```bash
ask() { kubectl get --raw "/api/v1/namespaces/monitoring/services/prometheus-server:80/proxy/api/v1/query?query=$1" | head -c 700; echo; echo; }
ask 'count%20by%20(node)%20(kube_pod_info)'
ask 'count%20by%20(namespace)%20(kube_pod_spec_volumes_persistentvolumeclaims_info)'
ask 'count(container_memory_working_set_bytes%7Bcontainer!=%22%22%7D)'
ask 'count%20by%20(node)%20(node_memory_MemAvailable_bytes)'
```

**Predict:** which namespaces keep data on a volume?

**Expect:**

- The first and last list your three nodes, each with a number.
- The second lists `kuma` and `monitoring`, and any other app of yours with a volume.
- The third gives one number, larger than zero.

**If one of them ends in `"result":[]`, stop and paste me the output.** There is nothing secret in it.

## 1.2 Branch (PC)

From the repo folder:

```powershell
git switch main
git pull
git switch -c lab/map-v2
& $HOME\venvs\lab-api\Scripts\Activate.ps1
cd lab-api
python -m unittest discover -s tests -t .
```

**Expect:** `(lab-api)` in front of your prompt, and `Ran 81 tests ... OK`. Stay in this window. **Every command in Sessions 1 to 4 runs from `lab-api`.** On another day, open PowerShell in the repo folder and run the `Activate.ps1` line and `cd lab-api` again.

## 1.3 One list for Ops and the map

Ops already has a list of apps it may restart. The map needs the same one, so it moves to a file of its own.

**Paste.** New file.

**`lab-api/app/ops_services.py`**

```python
"""What the ops console may restart. ops.py acts on this list, and the live map links to it.

The name in the URL -> (namespace, deployment). Adding a line here does nothing until
k8s/ops/ops-rbac.yaml grants the same deployment. Both have to agree.
"""

SERVICES = {
    "homepage": ("homepage", "homepage"),
    "kuma": ("kuma", "uptime-kuma"),
    "sandbox-web": ("sandbox", "web"),
}
```

**`lab-api/app/ops.py`**: two edits.

1. Delete the block that starts with `# The allowlist:` and ends with the `}` below `"sandbox-web"`.
2. Below `from fastapi.responses import HTMLResponse`, add an empty line and this:

```python
from app.ops_services import SERVICES
```

### You write 1: `app_name` and `where_it_runs`

**Paste** the whole file over the old one, then fill in the four blanks. New are `HIDDEN_NAMESPACES`, `app_name`, `where_it_runs`, and a few lines in `build`.

Prometheus gives one row for each pod. The map wants one entry for each app, with everything added up. `where_it_runs` walks through the pods and collects them in a dictionary.

| Blank | Question |
|---|---|
| 1 | `"web-7d9f8c6b5".rsplit("-", 1)` gives the list `["web", "7d9f8c6b5"]`. Which position do you want? |
| 2 | Every row is one more pod. What do you add? |
| 3 | Which key of `p` holds the memory? The line below it shows the pattern |
| 4 | Each node should be listed once. Which two words check that something is **not** in a list yet? |

**`lab-api/app/overview_core.py`**

```python
"""Pure logic for the live map: turn facts from each source into one overview.

No Kubernetes and no network here, so the tests run without a cluster.
Every rule returns (state, detail). States: up, warn, down, maintenance, off, unknown.
Things from map.yaml can also be planned, not-connected or listed.
"""

from datetime import datetime, timedelta

# Display colors only. These never send an alert: Kuma and Grafana own alerting.
TEMP_WARN_C = 75
DISK_WARN_PCT = 80
RUNNING_GRACE = timedelta(minutes=10)

KUMA_STATES = {0: "down", 1: "up", 2: "warn", 3: "maintenance"}

AREAS = ("home", "core", "ephemeral", "outside")
AZURE_AREAS = ("core", "ephemeral")
# Replica counts and pod places would give a sandbox drill answer away.
HIDDEN_NAMESPACES = {"sandbox"}
PLAN_KINDS = {"home": "device", "core": "azure", "ephemeral": "azure", "outside": "outside"}


def node_state(ready: bool, cordoned: bool, temp_c: float | None, disk_pct: float | None) -> tuple[str, str]:
    if cordoned:  # someone did this on purpose, so it is not a problem
        return "maintenance", "cordoned" if ready else "cordoned, not ready"
    if not ready:
        return "down", "not ready"
    if temp_c is not None and temp_c >= TEMP_WARN_C:
        return "warn", f"{temp_c:.0f} C"
    if disk_pct is not None and disk_pct >= DISK_WARN_PCT:
        return "warn", f"disk {disk_pct:.0f}% full"
    return "up", "ready"


def deployment_state(want: int, ready: int, settled: bool) -> tuple[str, str]:
    if want == 0:
        return "off", "scaled to 0"
    if ready == 0:
        return "down", f"0 of {want} ready"
    if ready < want:
        return "warn", f"{ready} of {want} ready"
    if not settled:
        return "warn", "rollout not finished"
    return "up", f"{ready} of {want} ready"


def probed_state(answers: bool, settled: bool) -> tuple[str, str]:
    """For the sandbox: symptoms only. Replica counts would give an answer away."""
    if not answers:
        return "down", "not answering"
    if not settled:
        return "warn", "rollout not finished"
    return "up", "answering"


def cronjob_state(
    suspended: bool,
    running: bool,
    last_schedule: datetime | None,
    last_success: datetime | None,
    now: datetime,
) -> tuple[str, str]:
    if suspended:
        return "off", "suspended"
    if last_schedule is None:
        return "off", "has not run yet"
    if last_success is not None and last_success >= last_schedule:
        return "up", "last run succeeded"
    if running and now - last_schedule < RUNNING_GRACE:
        return "up", "running now"
    return "warn", "last run did not succeed"

def age_text(seconds: int | None) -> str:
    """How long ago something happened, in a human-readable way."""
    if seconds is None:
        return "Unknown"
    if seconds < 60:
        return f"{seconds} sec ago"
    if seconds < 3600:
        return f"{seconds // 60} min ago"
    if seconds < 86400:
        return f"{seconds // 3600} h ago"
    return f"{seconds // 86400} d ago"

def app_name(replicaset: str) -> str:
    """A Deployment named web makes ReplicaSets named web-7d9f8c6b5. Give back web."""
    return replicaset.rsplit("-", 1)[____]


def where_it_runs(pods: list[dict]) -> dict:
    """Pods grouped by app: {("kuma", "uptime-kuma"): {"nodes": ["pi-node2"], "pods": 1, ...}}."""
    apps = {}
    for p in pods:
        key = (p["namespace"], app_name(p["replicaset"]))
        app = apps.setdefault(key, {"nodes": [], "pods": 0, "memory_mb": 0, "restarts": 0, "keeps_data": False})
        app["pods"] += ____
        app["memory_mb"] += p[____]
        app["restarts"] += p["restarts"]
        if p["keeps_data"]:
            app["keeps_data"] = True
        if p["node"] ____ app["nodes"]:
            app["nodes"].append(p["node"])
            app["nodes"].sort()
    return apps


def plan_state(built: bool, week: int | None, area: str) -> tuple[str, str]:
    """For things in map.yaml that no source checks. Never claims up or off."""
    if not built:
        return "planned", f"Week {week}"
    if area in AZURE_AREAS:  # nothing asks Azure until J11
        return "not-connected", "not connected yet"
    return "listed", "not checked"


def check_plan(raw) -> dict:
    """map.yaml as {"items": [...], "lines": [...]}. Raises ValueError with a readable reason."""
    try:
        items = [{"id": i["id"], "name": i["name"], "area": i["area"], "built": i.get("built", True),
                  "week": i.get("week"), "check": i.get("check"), "shape": i.get("shape")} for i in raw["items"]]
        lines = [{"from": n["from"], "to": n["to"], "label": n.get("label", "")} for n in raw["lines"]]
    except (KeyError, TypeError) as exc:
        raise ValueError(f"map.yaml: missing or misplaced {exc}") from exc
    known = {i["id"] for i in items}
    if len(known) != len(items):
        raise ValueError("map.yaml: the same id is used twice")
    for i in items:
        if i["area"] not in AREAS:
            raise ValueError(f"map.yaml: {i['id']}: area '{i['area']}' does not exist")
        if not i["built"] and i["week"] is None:
            raise ValueError(f"map.yaml: {i['id']}: planned items need a week")
    for n in lines:
        for end in (n["from"], n["to"]):
            if end not in known and end not in AREAS and not end.startswith(("deployment/", "cronjob/", "node/")):
                raise ValueError(f"map.yaml: a line points at '{end}', which is not an id")
    return {"items": items, "lines": lines}


def plan_items(plan: list[dict], monitors: dict) -> list[dict]:
    kuma = {m["name"]: KUMA_STATES.get(m["status"], "unknown") for m in monitors["value"] or []}
    items = []
    for p in plan:
        state, detail = plan_state(p["built"], p["week"], p["area"])
        if p["built"] and p["check"]:
            if not monitors["ok"]:
                state, detail = "unknown", "Kuma is silent"
            elif p["check"] not in kuma:
                state, detail = "unknown", f"Kuma has no '{p['check']}'"
            else:
                state = detail = kuma[p["check"]]
        items.append({"id": p["id"], "kind": PLAN_KINDS[p["area"]], "name": p["name"], "namespace": None,
                      "area": p["area"], "state": state, "detail": detail, "shape": p["shape"]})
    return items


def plan_lines(lines: list[dict], items: list[dict]) -> list[dict]:
    """Adds a state to each line: built, planned (one end is planned) or missing (one end is gone)."""
    ends = {i["id"]: i["state"] for i in items} | dict.fromkeys(AREAS, "area")
    result = []
    for n in lines:
        states = (ends.get(n["from"]), ends.get(n["to"]))
        state = "missing" if None in states else "planned" if "planned" in states else "built"
        result.append({**n, "state": state})
    return result


def _item(kind: str, name: str, namespace: str | None, state: tuple[str, str], **extra) -> dict:
    parts = [kind, namespace, name] if namespace else [kind, name]
    return {"id": "/".join(parts), "kind": kind, "name": name, "namespace": namespace,
            "area": "home", "state": state[0], "detail": state[1], **extra}


def build(cluster: dict, metrics: dict, monitors: dict, now: datetime,
          plan: dict | None = None, pods: dict | None = None, ops: dict | None = None) -> dict:
    """Each argument is one source: {"ok": bool, "age_seconds": int | None, "value": ...}.

    When a source stops answering, ok is False and value is the last good answer (or None).
    """
    facts = cluster["value"] or {"nodes": [], "deployments": [], "cronjobs": []}
    readings = metrics["value"] or {}
    places = where_it_runs(pods["value"] or []) if pods else {}
    items = []

    for n in facts["nodes"]:
        r = readings.get(n["name"], {})
        fresh = metrics["ok"] and bool(r)
        temp, disk = r.get("temp_c"), r.get("disk_pct")
        # An old temperature must not turn a node yellow, so only fresh values are judged.
        state = node_state(n["ready"], n["cordoned"], temp if fresh else None, disk if fresh else None)
        items.append(_item("node", n["name"], None, state, readings={
            "state": "ok" if fresh else "unknown", "temp_c": temp, "disk_pct": disk,
            "cpu_pct": r.get("cpu_pct"), "mem_pct": r.get("mem_pct"), "temp_24h": r.get("temp_24h", []),
            "age_seconds": metrics["age_seconds"]}))

    for d in facts["deployments"]:
        if d["answers"] is None:
            state = deployment_state(d["want"], d["ready"], d["settled"])
        else:
            state = probed_state(d["answers"], d["settled"])
        key = (d["namespace"], d["name"])
        items.append(_item("deployment", d["name"], d["namespace"], state,
                           runs=None if d["namespace"] in HIDDEN_NAMESPACES else places.get(key),
                           ops=(ops or {}).get(key)))

    for c in facts["cronjobs"]:
        state = cronjob_state(c["suspended"], c["running"], c["last_schedule"], c["last_success"], now)
        age = None if c["last_success"] is None else int((now - c["last_success"]).total_seconds())
        items.append(_item("cronjob", c["name"], c["namespace"], state, last_success=c["last_success"], last_success_ago=age_text(age)))

    checks = [{"id": f"monitor/{m['id']}", "name": m["name"], "state": KUMA_STATES.get(m["status"], "unknown")}
              for m in monitors["value"] or []]

    # A silent source means "we do not know", never "everything is fine" or "everything is gone".
    if not cluster["ok"]:
        for i in items:
            i["state"], i["detail"] = "unknown", f"was: {i['state']}, {i['detail']}"
    if not monitors["ok"]:
        for m in checks:
            m["state"] = "unknown"

    items.sort(key=lambda i: (i["kind"], i["id"]))  # fixed order, so map blocks do not jump
    checks.sort(key=lambda m: m["name"].lower())
    everything = items + checks
    problems = [i["id"] for s in ("down", "warn") for i in everything if i["state"] == s]
    sources = {"kubernetes": cluster, "prometheus": metrics, "kuma": monitors}
    if pods is not None:
        sources["pod places"] = pods

    # Added last: these are drawn, but never counted as problems. The order of map.yaml is kept.
    wanted = {"items": [], "lines": []}
    if plan is not None:
        sources["map.yaml"] = plan
        wanted = plan["value"] or wanted
    items += plan_items(wanted["items"], monitors)

    if any(i["state"] == "down" for i in everything):
        status = "down"
    elif problems:
        status = "warn"
    elif not all(s["ok"] for s in sources.values()):
        status = "unknown"
    else:
        status = "up"

    return {
        "status": status,
        "generated_at": now,
        "problems": problems,
        "sources": {k: {"ok": s["ok"], "age_seconds": s["age_seconds"], "last_seen": age_text(s["age_seconds"])} for k, s in sources.items()},
        "items": items,
        "monitors": checks,
        "lines": plan_lines(wanted["lines"], items),
    }
```

- Why is the key the namespace **and** the name, and not only the name?
- `runs` is `None` for the sandbox, even if Prometheus had an answer. Why check it here as well as in the query?

## 1.4 Ask Prometheus

### You write 2: a query

**Paste.** Replace the whole file. Then replace the `____` in `QUERIES` with a query for the percentage of memory in use on each node.

- The line `disk_pct` does the same for the disk. Yours is simpler, because memory has no mount point.
- The metrics are `node_memory_MemAvailable_bytes` and `node_memory_MemTotal_bytes`.
- Available divided by total is what is **free**. You want what is used, times 100, one value for each `node`.
- Try it in Grafana first: Explore, Prometheus, Code. **Expect** three numbers between 0 and 100.
- Docs: <https://prometheus.io/docs/prometheus/latest/querying/operators/>

**`lab-api/app/overview.py`**

```python
"""Live map API: one read-only JSON view of the whole lab (k8s/map).

Runs from the lab-api image as its own Deployment with its own ServiceAccount, map-reader.
It has no login, so it must never return a secret or the cause of a sandbox fault.
"""

import json
import os
import threading
import time
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

import yaml
from fastapi import FastAPI, Request
from fastapi.responses import FileResponse

from app import overview_core
from app.ops_services import SERVICES

TIMEOUT_SECONDS = 4
CACHE_SECONDS = 15  # many page views, at most one round of calls every 15 seconds

PROMETHEUS_URL = os.environ.get("PROMETHEUS_URL", "http://prometheus-server.monitoring.svc.cluster.local")
KUMA_URL = os.environ.get("KUMA_URL", "http://uptime-kuma.kuma.svc.cluster.local:3001")
KUMA_SLUGS = os.environ.get("KUMA_SLUGS", "lab,apps,gw").split(",")
MAP_FILE = os.environ.get("MAP_FILE", "/etc/live-map/map.yaml")  # k8s/map/map.yaml, as a ConfigMap
OPS_URL = os.environ.get("OPS_URL", "")  # the ops console. The map only links to it
SKIP_NAMESPACES = set(os.environ.get("SKIP_NAMESPACES", "kube-system").split(","))

# Judged by asking the app itself. Some sandbox faults leave every pod Ready.
PROBES = {("sandbox", "web"): "http://web.sandbox.svc.cluster.local/healthz"}

QUERIES = {
    "temp_c": "max by (node) (node_thermal_zone_temp)",
    "disk_pct": 'max by (node) (100 * (1 - node_filesystem_avail_bytes{mountpoint="/"}'
                ' / node_filesystem_size_bytes{mountpoint="/"}))',
    "cpu_pct": '100 * (1 - avg by (node) (rate(node_cpu_seconds_total{mode="idle"}[5m])))',
    "mem_pct": ____,
}

# Never ask where sandbox pods are: that would give a drill answer away.
NOT_HIDDEN = 'namespace!~"' + "|".join(sorted(overview_core.HIDDEN_NAMESPACES | SKIP_NAMESPACES)) + '"'
POD_QUERIES = {
    "info": f'kube_pod_info{{{NOT_HIDDEN}, created_by_kind="ReplicaSet", node!=""}}'
            ' unless on (namespace, pod) (kube_pod_status_phase{phase=~"Succeeded|Failed"} == 1)',
    "memory": f'sum by (namespace, pod) (container_memory_working_set_bytes{{{NOT_HIDDEN}, container!=""}})',
    "restarts": f"sum by (namespace, pod) (kube_pod_container_status_restarts_total{{{NOT_HIDDEN}}})",
    "claims": f"count by (namespace, pod) (kube_pod_spec_volumes_persistentvolumeclaims_info{{{NOT_HIDDEN}}})",
}


class Source:
    """Calls fetch at most once per CACHE_SECONDS and remembers the last good answer."""

    def __init__(self, name, fetch):
        self.name, self.fetch = name, fetch
        self.lock = threading.Lock()
        self.ok, self.value, self.good_at, self.next_try = False, None, None, 0.0

    def read(self) -> dict:
        with self.lock:
            if time.monotonic() >= self.next_try:
                try:
                    self.value = self.fetch()
                    self.ok, self.good_at = True, time.monotonic()
                except Exception as exc:  # any failure means "unknown", never a 500
                    self.ok = False
                    print(f"source {self.name} failed: {type(exc).__name__}", flush=True)
                self.next_try = time.monotonic() + CACHE_SECONDS
            age = None if self.good_at is None else int(time.monotonic() - self.good_at)
            return {"ok": self.ok, "age_seconds": age, "value": self.value}


def get_json(url: str) -> dict:
    with urlopen(url, timeout=TIMEOUT_SECONDS) as response:
        return json.load(response)


def answers(url: str) -> bool:
    try:
        with urlopen(url, timeout=TIMEOUT_SECONDS) as response:
            return response.status == 200
    except OSError:  # refused, timed out, or an HTTP error
        return False


def fetch_cluster() -> dict:
    from kubernetes import client, config

    try:
        config.load_incluster_config()
    except config.ConfigException:
        config.load_kube_config()
    wait = {"_request_timeout": TIMEOUT_SECONDS}

    nodes = [
        {"name": n.metadata.name,
         "ready": any(c.type == "Ready" and c.status == "True" for c in n.status.conditions or []),
         "cordoned": bool(n.spec.unschedulable)}
        for n in client.CoreV1Api().list_node(**wait).items
    ]

    deployments = []
    for d in client.AppsV1Api().list_deployment_for_all_namespaces(**wait).items:
        if d.metadata.namespace in SKIP_NAMESPACES:
            continue
        want = d.spec.replicas or 0
        probe = PROBES.get((d.metadata.namespace, d.metadata.name))
        deployments.append({
            "name": d.metadata.name, "namespace": d.metadata.namespace,
            "want": want, "ready": d.status.ready_replicas or 0,
            "settled": (d.status.observed_generation or 0) >= d.metadata.generation
                       and (d.status.updated_replicas or 0) == want
                       and (d.status.replicas or 0) == want
                       and (d.status.available_replicas or 0) == want,
            "answers": answers(probe) if probe else None,
        })

    cronjobs = [
        {"name": c.metadata.name, "namespace": c.metadata.namespace,
         "suspended": bool(c.spec.suspend), "running": bool(c.status.active),
         "last_schedule": c.status.last_schedule_time, "last_success": c.status.last_successful_time}
        for c in client.BatchV1Api().list_cron_job_for_all_namespaces(**wait).items
        if c.metadata.namespace not in SKIP_NAMESPACES
    ]
    return {"nodes": nodes, "deployments": deployments, "cronjobs": cronjobs}


def prometheus(query: str) -> list[dict]:
    return get_json(f"{PROMETHEUS_URL}/api/v1/query?{urlencode({'query': query})}")["data"]["result"]


def fetch_metrics() -> dict:
    """{"pi-node1": {"temp_c": 51.2, "disk_pct": 23.4, ..., "temp_24h": [50.1, ...]}, ...}"""
    found: dict[str, dict] = {}
    for key, query in QUERIES.items():
        for row in prometheus(query):
            node = row["metric"].get("node")
            if node:
                found.setdefault(node, {})[key] = round(float(row["value"][1]), 1)

    now = int(time.time())  # one point every 30 minutes, for the last 24 hours
    span = urlencode({"query": QUERIES["temp_c"], "start": now - 86400, "end": now, "step": 1800})
    for row in get_json(f"{PROMETHEUS_URL}/api/v1/query_range?{span}")["data"]["result"]:
        if row["metric"].get("node") in found:
            found[row["metric"]["node"]]["temp_24h"] = [round(float(v), 1) for _, v in row["values"]]
    return found


def fetch_pods() -> list[dict]:
    """Every pod that belongs to a Deployment, with its node. From kube-state-metrics."""
    by_pod = {}
    for key in ("memory", "restarts", "claims"):
        by_pod[key] = {(r["metric"]["namespace"], r["metric"]["pod"]): float(r["value"][1])
                       for r in prometheus(POD_QUERIES[key])}
    pods = []
    for row in prometheus(POD_QUERIES["info"]):
        m = row["metric"]
        pod = (m["namespace"], m["pod"])
        pods.append({"namespace": m["namespace"], "replicaset": m["created_by_name"], "node": m["node"],
                     "memory_mb": round(by_pod["memory"].get(pod, 0) / 1024**2),
                     "restarts": int(by_pod["restarts"].get(pod, 0)),
                     "keeps_data": pod in by_pod["claims"]})
    if not pods:  # map-api itself always runs, so an empty answer means kube-state-metrics is silent
        raise LookupError("no pods in Prometheus")
    return pods


def fetch_monitors() -> list[dict]:
    """Newest heartbeat of every monitor on the published status pages. Needs no login."""
    found = {}
    for slug in KUMA_SLUGS:
        page = get_json(f"{KUMA_URL}/api/status-page/{slug}")
        beats = get_json(f"{KUMA_URL}/api/status-page/heartbeat/{slug}")["heartbeatList"]
        for group in page["publicGroupList"]:
            for m in group["monitorList"]:
                newest = max(beats.get(str(m["id"]), []), key=lambda b: b["time"], default=None)
                found[m["id"]] = {"id": m["id"], "name": m["name"],
                                  "status": newest["status"] if newest else None}
    return list(found.values())


def fetch_plan() -> dict:
    try:
        return overview_core.check_plan(yaml.safe_load(Path(MAP_FILE).read_text(encoding="utf-8")))
    except (ValueError, yaml.YAMLError) as exc:
        print(exc, flush=True)  # map.yaml is public, so the reason can go in the log
        raise


CLUSTER = Source("kubernetes", fetch_cluster)
METRICS = Source("prometheus", fetch_metrics)
MONITORS = Source("kuma", fetch_monitors)
PLAN = Source("map.yaml", fetch_plan)
PODS = Source("pod places", fetch_pods)

app = FastAPI(title="Lab map", docs_url=None, redoc_url=None, openapi_url=None)


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


@app.get("/api/v1/overview")
def overview() -> dict:
    result = overview_core.build(CLUSTER.read(), METRICS.read(), MONITORS.read(), datetime.now(UTC),
                                 plan=PLAN.read(), pods=PODS.read(), ops={v: k for k, v in SERVICES.items()})
    return {**result, "ops_url": OPS_URL}


# The page: plain files next to this one, in map_page/. Only the paths listed here are served.
PAGE_DIR = Path(__file__).parent / "map_page"
PAGE_FILES = {"/": "map_page.html"} | {f"/{name}": name for name in (
    "map_page.css", "map_page.js", "map_iso.css", "map_iso.js", "map_lines.js")}
PAGE_HEADERS = {
    "Cache-Control": "no-cache",  # after a release, the browser must not keep the old page
    "Content-Security-Policy": "default-src 'self'",  # run only our own files, no inline scripts
}


def page(request: Request) -> FileResponse:
    return FileResponse(PAGE_DIR / PAGE_FILES[request.url.path], headers=PAGE_HEADERS)


for path in PAGE_FILES:  # one list decides what is served, so a file can't be forgotten
    app.get(path)(page)
```

- `fetch_pods` raises an error when it finds no pods at all. Why is an empty answer not simply "no pods"?
- In `POD_QUERIES`, what does the `unless` part throw away?

## 1.5 Tests and preview

**Paste.** New file.

**`lab-api/tests/test_places.py`**

```python
"""Which app runs where. No cluster and no Prometheus needed."""

import unittest
from datetime import UTC, datetime
from unittest.mock import patch

from app import ops, overview
from app.overview_core import app_name, build, where_it_runs

NOW = datetime(2026, 12, 30, 12, 0, tzinfo=UTC)


def pod(app, node, namespace="monitoring", **extra):
    return {"namespace": namespace, "replicaset": f"{app}-7d9f8c6b5", "node": node,
            "memory_mb": 100, "restarts": 1, "keeps_data": False, **extra}


def source(value, ok=True):
    return {"ok": ok, "age_seconds": 0, "value": value}


def result(deployments, pods, ops_names=None):
    facts = {"nodes": [], "cronjobs": [], "deployments": [
        {"namespace": ns, "name": name, "want": 1, "ready": 1, "settled": True, "answers": None}
        for ns, name in deployments]}
    return build(source(facts), source({}), source([]), NOW, pods=pods, ops=ops_names)["items"]


class Places(unittest.TestCase):
    def test_app_name_drops_only_the_last_part(self):
        self.assertEqual(app_name("web-7d9f8c6b5"), "web")
        self.assertEqual(app_name("prometheus-kube-state-metrics-5f6d"), "prometheus-kube-state-metrics")

    def test_one_pod(self):
        self.assertEqual(where_it_runs([pod("grafana", "pi-node2", keeps_data=True)]), {
            ("monitoring", "grafana"): {"nodes": ["pi-node2"], "pods": 1, "memory_mb": 100, "restarts": 1, "keeps_data": True}})

    def test_copies_are_added_up_and_nodes_listed_once(self):
        web = where_it_runs([pod("web", "pi-node3"), pod("web", "pi-node1"), pod("web", "pi-node3")])[("monitoring", "web")]
        self.assertEqual((web["pods"], web["memory_mb"], web["restarts"]), (3, 300, 3))
        self.assertEqual(web["nodes"], ["pi-node1", "pi-node3"])

    def test_same_name_in_two_namespaces_stays_apart(self):
        self.assertEqual(len(where_it_runs([pod("web", "pi-node1", "a"), pod("web", "pi-node1", "b")])), 2)


class NoSpoilers(unittest.TestCase):
    def test_the_sandbox_never_gets_a_place(self):
        items = result([("sandbox", "web")], source([pod("web", "pi-node1", "sandbox")]))
        self.assertIsNone(items[0]["runs"])

    def test_prometheus_is_never_asked_about_the_sandbox(self):
        for name, query in overview.POD_QUERIES.items():
            self.assertIn('namespace!~"kube-system|sandbox"', query, name)


class Build(unittest.TestCase):
    def test_an_app_without_a_pod_has_no_place(self):
        self.assertIsNone(result([("a", "gone")], source([pod("web", "pi-node1")]))[0]["runs"])

    def test_silence_keeps_the_last_place(self):
        items = result([("monitoring", "web")], source([pod("web", "pi-node1")], ok=False))
        self.assertEqual(items[0]["runs"]["nodes"], ["pi-node1"])

    def test_ops_name(self):
        names = {v: k for k, v in ops.SERVICES.items()}
        items = result([("kuma", "uptime-kuma"), ("monitoring", "grafana")], None, names)
        self.assertEqual({i["name"]: i["ops"] for i in items}, {"uptime-kuma": "kuma", "grafana": None})


class Fetch(unittest.TestCase):
    def test_no_pods_at_all_counts_as_silence(self):
        with patch("app.overview.prometheus", return_value=[]), self.assertRaises(LookupError):
            overview.fetch_pods()


if __name__ == "__main__":
    unittest.main()
```

**`lab-api/tests/test_overview.py`**: replace the line that starts with `self.assertEqual(node["readings"],` with this one. Keep the indentation.

```python
        self.assertEqual((node["readings"]["state"], node["readings"]["temp_c"]), ("unknown", 90.0))
```

**Paste.** Replace the whole file. The preview now makes up places and readings too, and has a `many` mode with 36 apps.

**`lab-api/preview.py`**

```python
"""See the map page on your PC with made-up lab data. Not part of the image.

Usage, from the lab-api folder: python preview.py [good | busy | new-app | many | silent]
Then open http://localhost:8000. Stop it with Ctrl+C. It reads the real k8s/map/map.yaml.
"""

import math
import os
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path

os.environ.setdefault("OPS_URL", "https://ops.example.test")
os.environ.setdefault("MAP_FILE", str(Path(__file__).resolve().parent.parent / "k8s" / "map" / "map.yaml"))

import uvicorn

from app import overview

APPS = ["headlamp/headlamp", "homepage/homepage", "kuma/uptime-kuma", "map/map-api", "monitoring/grafana",
        "monitoring/prometheus-kube-state-metrics", "monitoring/prometheus-server",
        "nginx-ingress/f5-ingress-nginx-ingress-controller", "ops/ops-api", "pulse/lab-api",
        "sandbox/web", "tailscale/operator"]
JOBS = ["pulse/healthchecks-ping", "pulse/lab-digest", "pulse/lab-pulse", "pulse/wow-nudge", "pulse/wow-weekly",
        "sandbox/scenario-check", "sandbox/scenario-reset", "sandbox/scenario-reveal", "sandbox/scenario-run",
        "triage/triage"]
SUSPENDED = {"sandbox/scenario-reset", "sandbox/scenario-reveal", "sandbox/scenario-run", "triage/triage"}
CHECKS = ["K3s API (node2)", "K3s API (node3)", "pi-gw up", "pi-node1 SSH", "pi-node2 SSH", "pi-node3 SSH"]


MANY = [f"sample/app-{n}" for n in range(1, 25)]
KEEPS_DATA = {"kuma/uptime-kuma", "monitoring/grafana", "monitoring/prometheus-server"}


def apps_for(mode: str) -> list[str]:
    return APPS + {"new-app": ["demo/hello-map"], "many": MANY}.get(mode, [])


def pods(mode: str) -> list[dict]:
    """One pod for each app, spread over the nodes in turn. The first app has two."""
    found = [{"namespace": a.split("/")[0], "replicaset": f"{a.split('/')[1]}-7d9f8c6b5", "node": f"pi-node{n % 3 + 1}",
              "memory_mb": 40 + 13 * (n % 7), "restarts": n % 3, "keeps_data": a in KEEPS_DATA}
             for n, a in enumerate(apps_for(mode)) if not a.startswith("sandbox/")]
    return found + [{**found[0], "node": "pi-node3"}]


def cluster(mode: str) -> dict:
    now = datetime.now(UTC)
    apps = apps_for(mode)
    busy = mode == "busy"
    return {
        "nodes": [{"name": f"pi-node{n}", "ready": True, "cordoned": busy and n == 3} for n in (1, 2, 3)],
        "deployments": [
            {"namespace": a.split("/")[0], "name": a.split("/")[1], "want": 1, "settled": True,
             "ready": 0 if busy and a == "homepage/homepage" else 1,
             "answers": not busy if a == "sandbox/web" else None} for a in apps],
        "cronjobs": [
            {"namespace": j.split("/")[0], "name": j.split("/")[1], "suspended": j in SUSPENDED, "running": False,
             "last_schedule": now - timedelta(minutes=9),
             "last_success": now - timedelta(minutes=8 if not (busy and j == "pulse/lab-digest") else 1500)}
            for j in JOBS],
    }


def use(mode: str) -> None:
    """Swaps the four network calls for made-up answers. Everything after them is the real app."""
    def silent():
        raise OSError("silent on purpose")

    overview.CLUSTER.fetch = lambda: cluster(mode)
    def readings():
        warm = {"pi-node1": 47.0, "pi-node2": 78.0 if mode == "busy" else 52.0, "pi-node3": 45.0}
        return {name: {"temp_c": now, "disk_pct": 38.0, "cpu_pct": 14.0, "mem_pct": 41.0,
                       "temp_24h": [round(now - 4 + 3 * math.sin(i / 6 + now), 1) for i in range(48)] + [now]}
                for name, now in warm.items()}

    overview.METRICS.fetch = silent if mode == "silent" else readings
    overview.PODS.fetch = silent if mode == "silent" else lambda: pods(mode)
    overview.MONITORS.fetch = silent if mode == "silent" else lambda: [
        {"id": n, "name": name, "status": 1} for n, name in enumerate(CHECKS, start=1)]


if __name__ == "__main__":
    chosen = sys.argv[1] if len(sys.argv) > 1 else "good"
    if chosen not in ("good", "busy", "new-app", "many", "silent"):
        sys.exit(__doc__)
    use(chosen)
    uvicorn.run(overview.app, host="127.0.0.1", port=8000, log_level="warning")
```

**`lab-api/app/map_page/map_page.js`**: in `itemRow`, replace the last line, `return row(item.name, item.namespace, item.state, item.detail);`, with:

```javascript
  const where = item.runs ? `${item.namespace}, on ${item.runs.nodes.join(", ")}` : item.namespace;
  return row(item.name, where, item.state, item.detail);
```

## 1.6 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py
```

**Expect:** `SyntaxError` or a failed test while a blank in the Python is left, then `Ran 91 tests ... OK`. No test can check your query, because only Prometheus understands it. That is why you tried it in Grafana.

Open `http://localhost:8000/#list` and open **Apps**.

- `grafana` says `monitoring, on pi-node2`. `headlamp` runs on two nodes.
- **Predict:** what does `web` in `sandbox` say? It must not name a node.
- Data sources has a fifth one, `pod places`.

Ctrl+C, then commit:

```powershell
cd ..
git add docs/live-map/build-4-map-v2.md
git add lab-api/app/ops_services.py
git add lab-api/app/ops.py
git add lab-api/app/overview_core.py
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.js
git add lab-api/preview.py
git add lab-api/tests/test_places.py
git add lab-api/tests/test_overview.py
git status --short
git commit -m "Live map v2: which app runs on which node"
cd lab-api
```

**Session 1 done:** the lab knows where everything runs, without a single new permission.

---

# Session 2: the new look

The old map goes away in this session, and the new one arrives in Session 3. In between, the Map page is empty. Nothing ships until Session 5, so your live page keeps working.

## 2.1 The page and its colors

**Paste.** Replace the whole file.

**`lab-api/app/map_page/map_page.html`**

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#101214">
  <title>Wake Lab</title>
  <link rel="stylesheet" href="/map_page.css">
  <script src="/map_bar.js" defer></script>
  <script src="/map_page.js" defer></script>
</head>
<body>
  <header>
    <h1>Wake Lab</h1>
    <p id="headline" role="status">Loading</p>
    <p id="updated"></p>
    <nav aria-label="Pages">
      <a id="map-link" href="#map">Map</a>
      <a id="nodes-link" href="#nodes">Nodes</a>
      <a id="list-link" href="#list">List</a>
      <a id="ops-link" href="#" hidden>Ops &#8599;</a>
      <button id="theme" type="button">Colors</button>
    </nav>
  </header>

  <!-- map_bar.js fills the values. -->
  <dl id="bar">
    <div><dt>Nodes</dt><dd id="bar-nodes"></dd></div>
    <div><dt>Apps</dt><dd id="bar-apps"></dd></div>
    <div><dt>Jobs</dt><dd id="bar-jobs"></dd></div>
    <div><dt>Kuma checks</dt><dd id="bar-checks"></dd></div>
    <div><dt>Azure this month</dt><dd class="quiet">not connected yet</dd></div>
    <div><dt>Azure session</dt><dd class="quiet">not connected yet</dd></div>
    <div><dt>Nightly destroy</dt><dd id="bar-destroy"></dd></div>
    <div><dt id="bar-day"></dt><dd id="bar-clock"></dd></div>
  </dl>

  <!-- map_iso.js draws the map, map_info.js fills the info box. -->
  <main id="map-view" hidden>
    <aside id="info" aria-live="polite"></aside>
    <div id="map-scroll"></div>
    <p id="map-notes"><span class="key">Its data is stored on that node</span> <span id="map-missing"></span></p>
  </main>

  <!-- map_nodes.js draws one card per node. -->
  <main id="nodes-view" hidden></main>

  <!-- One block per group. map_page.js fills each list and its count, and never touches open/closed. -->
  <main id="list-view">
    <section id="problems-box" hidden><h2>Problems</h2><ul id="problems"></ul></section>
    <details open><summary>Nodes <span id="nodes-count"></span></summary><ul id="nodes"></ul></details>
    <details><summary>Apps <span id="apps-count"></span></summary><ul id="apps"></ul></details>
    <details><summary>Jobs <span id="jobs-count"></span></summary><ul id="jobs"></ul></details>
    <details><summary>Kuma checks <span id="checks-count"></span></summary><ul id="checks"></ul></details>
    <details><summary>Home, outside the cluster <span id="outside-cluster-count"></span></summary><ul id="outside-cluster"></ul></details>
    <details><summary>Azure core <span id="core-count"></span></summary><ul id="core"></ul></details>
    <details><summary>Azure ephemeral <span id="ephemeral-count"></span></summary><ul id="ephemeral"></ul></details>
    <details><summary>Outside services <span id="outside-count"></span></summary><ul id="outside"></ul></details>
    <details open><summary>Data sources <span id="sources-count"></span></summary><ul id="sources"></ul></details>
  </main>
</body>
</html>
```

**Paste.** Replace the whole file. The colors are two blocks of names at the top. Everything below only uses the names, so a third scheme later is one more block.

**`lab-api/app/map_page/map_page.css`**

```css
/* Two color schemes. Everything else in the CSS uses these names, never a color of its own. */
:root {  /* Forged steel */
  --bg: #101214; --panel: #1b1e22; --rule: #31363c; --edge: #4a5159;
  --text: #e8eaec; --muted: #a9b0b7; --accent: #ff7a2e; --on-accent: #1a0d04;
  --home: #d3d9de; --home-top: #c4ccd3; --home-left: #7e8993; --home-right: #545d66;
  --home-slab: #24282d; --home-side: #1a1d21;
  --core: #4fc3d9; --core-left: #2a8296; --core-right: #1c5a69; --core-slab: #15313a; --core-side: #0f242b;
  --eph: #8fb8f2; --eph-slab: #1b2a40; --eph-side: #141f30;
  --out: #d8c9a8; --out-left: #978867; --out-right: #6a5f47; --out-slab: #2b2820; --out-side: #201e18;
  --hollow: #14222b; --empty: #16181b;
  --down: #ff8f7a; --down-left: #d64d38; --down-right: #983225;
  --warn: #ffd76a; --warn-left: #d0a02e; --warn-right: #94701b;
  --maintenance: #74e0f2;
}
:root[data-theme="cold"] {  /* Cold iron */
  --bg: #0a0f14; --panel: #131b23; --rule: #26333f; --edge: #3e5061;
  --text: #e6edf3; --muted: #a0b0bf; --accent: #4cc9f0; --on-accent: #04202b;
  --home: #bcd0e2; --home-top: #9db4c9; --home-left: #5a748c; --home-right: #3a4f63;
  --home-slab: #182430; --home-side: #111a23;
  --core: #5fe0c8; --core-left: #2f9a88; --core-right: #1f695d; --core-slab: #113430; --core-side: #0c2623;
  --eph: #99bdff; --eph-slab: #172a50; --eph-side: #111f3c;
  --out: #dfe3e8; --out-left: #949ca6; --out-right: #666e78; --out-slab: #23282e; --out-side: #191d22;
  --hollow: #10222d; --empty: #0e151b;
}

[hidden] { display: none !important; }
body {
  margin: 0 auto; max-width: 1500px; padding: 16px;
  background: var(--bg); color: var(--text); font: 16px/1.45 "Segoe UI", system-ui, sans-serif;
}
/* Bahnschrift comes with Windows. Other systems use their own narrow font. */
h1, h2, .title { font-family: Bahnschrift, "Barlow Condensed", "Arial Narrow", sans-serif; font-stretch: 75%; font-weight: 700; }
h1 { margin: 0; font-size: 32px; line-height: 1; }
h2 { margin: 0; font-size: 26px; line-height: 1.15; }
p { margin: 0; }
ul { margin: 0; padding: 0; list-style: none; }
a { color: inherit; }
a:focus-visible, button:focus-visible, summary:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }

header { display: flex; flex-wrap: wrap; align-items: baseline; gap: 6px 18px; }
#headline.down { color: var(--down); }
#headline.warn, #headline.unknown { color: var(--warn); }
#updated { color: var(--muted); font-size: 14px; }
nav { display: flex; flex-wrap: wrap; gap: 4px; margin-left: auto; padding: 4px; background: var(--panel); border-radius: 3px; }
nav a, nav button {
  padding: 8px 16px; border: 0; border-radius: 2px; background: none; color: var(--text);
  font: inherit; text-decoration: none; cursor: pointer;
}
nav a:hover, nav button:hover { background: var(--rule); }
nav a[aria-current="page"] { background: var(--accent); color: var(--on-accent); font-weight: 600; }
nav button { color: var(--muted); }

#bar { display: grid; grid-template-columns: repeat(auto-fit, minmax(135px, 1fr)); gap: 1px; margin: 16px 0 20px; background: var(--rule); border-radius: 3px; overflow: hidden; }
#bar div { padding: 9px 14px; background: var(--panel); }
#bar dt { color: var(--muted); font-size: 13px; }
#bar dd { margin: 0; font-weight: 600; white-space: nowrap; }
#bar .quiet { color: var(--muted); font-size: 14px; font-weight: 400; }
#bar .down { color: var(--down); }
#bar .warn, #bar .unknown { color: var(--warn); }

/* The list */
summary { margin-top: 12px; padding: 12px 0; cursor: pointer; font-weight: 600; }
summary span { color: var(--muted); font-weight: 400; }
#list-view ul { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(340px, 100%), 1fr)); gap: 8px; }
#list-view li { display: flex; justify-content: space-between; gap: 16px; padding: 10px 14px; border: 0 solid var(--home); border-left-width: 4px; background: var(--panel); }
li .name { min-width: 0; overflow-wrap: anywhere; }
li .name small { display: block; color: var(--muted); font-size: 14px; }
li .detail { max-width: 55%; text-align: right; }
/* The state is always written in words too, so color is never the only signal. */
#list-view .down { border-color: var(--down); }
#list-view .warn { border-color: var(--warn); }
#list-view .maintenance { border-color: var(--maintenance); }
#list-view .off, #list-view .unknown, #list-view .planned, #list-view .not-connected { border-color: var(--muted); border-left-style: dashed; }
.down .detail { color: var(--down); }
.warn .detail { color: var(--warn); }
.off .detail, .unknown .detail, .planned .detail, .not-connected .detail, .listed .detail { color: var(--muted); }

/* The page itself lost contact: everything below the header is old. */
body.stale main, body.stale #bar { opacity: 0.5; }
body.stale #updated { color: var(--warn); }

@media (min-width: 800px) { body { padding: 24px 32px 36px; } }
```

## 2.2 The bar

**Paste, then explain.** New file.

**`lab-api/app/map_page/map_bar.js`**

```javascript
"use strict";
// The bar at the top, the clock and the color switch.

const DESTROY_UTC = [4, 23]; // the cron line in .github/workflows/lab-nightly-cleanup.yml
const EASTERN = { timeZone: "America/New_York" }; // follows daylight saving by itself
const THEMES = ["steel", "cold"];

const easternTime = (date) => date.toLocaleTimeString("en-US", { ...EASTERN, hour: "numeric", minute: "2-digit" });

function setBar(id, text, state) {
  $(`bar-${id}`).textContent = text;
  $(`bar-${id}`).className = state;
}

// "13 up", or the worst thing first: "1 down". Things that are off on purpose don't count.
function summary(items) {
  const count = (state) => items.filter((i) => i.state === state).length;
  for (const state of ["down", "warn", "unknown"]) {
    if (count(state) > 0) return [`${count(state)} ${state === "warn" ? "warning" : state}`, state];
  }
  return items.length ? [`${count("up")} up`, "up"] : ["none", "unknown"];
}

function drawBar(data) {
  const kind = (k) => data.items.filter((i) => i.kind === k);
  const nodes = kind("node");
  const ready = nodes.filter((n) => n.state !== "unknown" && !n.detail.includes("not ready")).length;
  setBar("nodes", `${ready} of ${nodes.length} ready`, ready < nodes.length ? "down" : summary(nodes)[1]);
  setBar("apps", ...summary(kind("deployment")));
  setBar("jobs", ...summary(kind("cronjob")));
  setBar("checks", ...summary(data.monitors));
}

function drawClock() {
  const now = new Date();
  $("bar-day").textContent = now.toLocaleDateString("en-US", { ...EASTERN, weekday: "short", month: "short", day: "numeric" });
  $("bar-clock").textContent = `${easternTime(now)} ET`;
  const destroy = new Date();
  destroy.setUTCHours(...DESTROY_UTC, 0, 0);
  if (destroy < now) destroy.setUTCDate(destroy.getUTCDate() + 1);
  $("bar-destroy").textContent = easternTime(destroy);
}

// The browser remembers the color scheme. Without storage the page still works, it just forgets.
function savedTheme() {
  try { return localStorage.getItem("theme"); } catch { return null; }
}

function setTheme(name) {
  document.documentElement.dataset.theme = name;
  $("theme").title = `Colors: ${name === "cold" ? "Cold iron" : "Forged steel"}`;
  try { localStorage.setItem("theme", name); } catch { /* private window */ }
}

document.addEventListener("DOMContentLoaded", () => {
  setTheme(THEMES.includes(savedTheme()) ? savedTheme() : THEMES[0]);
  $("theme").addEventListener("click", () => {
    const next = (THEMES.indexOf(document.documentElement.dataset.theme) + 1) % THEMES.length;
    setTheme(THEMES[next]);
  });
  drawClock();
  setInterval(drawClock, 1000);
});
```

- The nightly destroy runs at 04:23 UTC. Why does the bar not simply say "11:23 PM"?
- What happens to the color switch in a private window, where the browser saves nothing?

## 2.3 The page script

**Paste.** Replace the whole file. The list works as before. New are the page switch at the bottom, and the loop at the end of `draw` that hands the data to the other files.

**`lab-api/app/map_page/map_page.js`**

```javascript
"use strict";
// Gets /api/v1/overview, draws the list, and hands the same data to the map and the Nodes page.
// Read-only: it only ever sends GET.
// Text goes in with textContent, never as HTML, so a name can't inject code.

const REFRESH_MS = 30000;
let lastGood = null; // when the page last got an answer

const $ = (id) => document.getElementById(id);

function row(name, note, state, detail) {
  const li = document.createElement("li");
  li.className = state;
  const left = document.createElement("span");
  left.className = "name";
  left.textContent = name;
  if (note) {
    const small = document.createElement("small");
    small.textContent = note;
    left.append(small);
  }
  const right = document.createElement("span");
  right.className = "detail";
  right.textContent = detail;
  li.append(left, right);
  return li;
}

function nodeNote(item) {
  const r = item.readings;
  if (r.temp_c === null || r.disk_pct === null) return "no readings";
  const text = `${Math.round(r.temp_c)} °C, disk ${Math.round(r.disk_pct)}% used`;
  return r.state === "ok" ? text : `${text} (old reading)`;
}

function itemRow(item) {
  if (item.kind === "node") return row(item.name, nodeNote(item), item.state, item.detail);
  if (item.kind === "cronjob") {
    return row(item.name, `${item.namespace}, last success ${item.last_success_ago}`, item.state, item.detail);
  }
  const where = item.runs ? `${item.namespace}, on ${item.runs.nodes.join(", ")}` : item.namespace;
  return row(item.name, where, item.state, item.detail);
}

const checkRow = (check) => row(check.name, "Kuma check", check.state, check.state);

const WORDS = { "not-connected": "not connected yet", listed: "not checked" };

function fill(id, things, toRow) {
  const count = {};
  for (const t of things) count[t.state] = (count[t.state] || 0) + 1;
  $(id).replaceChildren(...things.map(toRow));
  $(`${id}-count`).textContent = Object.entries(count).map(([state, n]) => `${n} ${WORDS[state] || state}`).join(", ");
}

function headline(data) {
  const n = data.problems.length;
  if (n > 0) return n === 1 ? "1 problem" : `${n} problems`;
  if (data.status === "unknown") return "No known problems, but a data source is silent";
  return "Everything is up";
}

function draw(data) {
  $("headline").textContent = headline(data);
  $("headline").className = data.status;

  const everything = [...data.items, ...data.monitors];
  const broken = data.problems.map((id) => everything.find((t) => t.id === id));
  $("problems").replaceChildren(...broken.map((t) => (t.kind ? itemRow(t) : checkRow(t))));
  $("problems-box").hidden = broken.length === 0;

  const kind = (k) => data.items.filter((i) => i.kind === k);
  fill("nodes", kind("node"), itemRow);
  fill("apps", kind("deployment"), itemRow);
  fill("jobs", kind("cronjob"), itemRow);
  fill("checks", data.monitors, checkRow);

  const area = (a) => data.items.filter((i) => i.area === a);
  fill("outside-cluster", kind("device"), itemRow);
  fill("core", area("core"), itemRow);
  fill("ephemeral", area("ephemeral"), itemRow);
  fill("outside", area("outside"), itemRow);

  const sources = Object.entries(data.sources).map(([name, s]) => ({ name, state: s.ok ? "up" : "unknown", ...s }));
  fill("sources", sources, (s) => row(s.name, "", s.state, s.ok ? "answering" : `silent, last seen ${s.last_seen}`));
  $("ops-link").hidden = !data.ops_url;
  if (data.ops_url) $("ops-link").href = data.ops_url;
  for (const other of [drawBar]) {
    try { other(data); } catch (error) { console.error(error); } // a bug there must not break the list
  }
}

function showAge() {
  if (lastGood === null) return;
  const seconds = Math.round((Date.now() - lastGood) / 1000);
  const stale = seconds > (REFRESH_MS / 1000) * 2.5; // two refreshes missed
  document.body.classList.toggle("stale", stale);
  $("updated").textContent = stale
    ? `Lost contact with the lab. This is ${Math.round(seconds / 60)} min old.`
    : `Updated ${seconds} s ago`;
}

async function refresh() {
  try {
    const response = await fetch("/api/v1/overview", { cache: "no-store", signal: AbortSignal.timeout(20000) });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    draw(await response.json());
    lastGood = Date.now();
  } catch (error) {
    console.error(error);
    if (lastGood === null) $("headline").textContent = "Can't reach the lab";
  }
  showAge();
}

// The address decides the page, so each one can be bookmarked. A narrow screen starts with the list.
const VIEWS = ["map", "nodes", "list"];
function showView() {
  const wide = window.matchMedia("(min-width: 800px)").matches;
  const asked = location.hash.slice(1);
  const view = VIEWS.includes(asked) ? asked : wide ? "map" : "list";
  for (const name of VIEWS) {
    $(`${name}-view`).hidden = name !== view;
    $(`${name}-link`).setAttribute("aria-current", name === view ? "page" : "false");
  }
}

showView();
window.addEventListener("hashchange", showView);
refresh();
setInterval(refresh, REFRESH_MS);
setInterval(showAge, 1000);
// Browsers slow timers down in background tabs, so refresh at once when the page is opened again.
document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
```

**`lab-api/app/overview.py`**: near the end, replace the line with the file names, the one that ends in `"map_lines.js")}`, with:

```python
    "map_page.css", "map_page.js", "map_bar.js")}
```

Remove the script that drew the old lines:

```powershell
git rm app/map_page/map_lines.js
```

## 2.4 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py busy
```

Open `http://localhost:8000/#list`.

**Predict:** which boxes in the bar are red, and which are yellow?

**Expect:**

- 91 tests pass.
- Steel colors. The bar says `3 of 3 ready` in yellow, because pi-node2 is too warm. Then `2 down` in red, `1 warning` in yellow, and `6 up`.
- The clock shows your time with `ET`. The nightly destroy says `11:23 PM`.
- **Colors** switches to Cold iron. Reload, and it stays.
- **Ops** is there. In the preview its address is made up, so don't click it. The Map and Nodes pages are empty.

Ctrl+C, then commit:

```powershell
cd ..
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.css
git add lab-api/app/map_page/map_page.js
git add lab-api/app/map_page/map_bar.js
git status --short
git commit -m "Live map v2: new colors, the bar and the clock"
cd lab-api
```

**Session 2 done:** no more purple.

---

# Session 3: the map

## 3.1 The info box

**Paste, then explain.** New file.

**`lab-api/app/map_page/map_info.js`**

```javascript
"use strict";
// The info box: everything about the one thing you clicked.
// An id is an item id from the API, or "tile/<name>" for one of the small platforms.

function element(tag, text, className) {
  const el = document.createElement(tag);
  if (text) el.textContent = text;
  if (className) el.className = className;
  return el;
}

// Rows of "name ... value".
function rows(pairs) {
  const list = element("ul", "", "rows");
  for (const [left, right, state] of pairs) {
    const li = element("li");
    li.append(element("span", left), element("span", right, state));
    list.append(li);
  }
  return list;
}

function linkButton(text, href) {
  const a = element("a", text, "button");
  a.href = href;
  return a;
}

// "alerts → Discord" for every line of map.yaml that touches one of these ids.
function connections(data, ids) {
  const nameOf = (id) => TILES[id]?.title || data.items.find((i) => i.id === id)?.name || id;
  return data.lines.filter((l) => l.state !== "missing" && ids.includes(l.from) !== ids.includes(l.to))
    .map((l) => (ids.includes(l.from) ? [l.label, `→ ${nameOf(l.to)}`] : [l.label, `← ${nameOf(l.from)}`]));
}

const percent = (n) => (n === null || n === undefined ? "no reading" : `${Math.round(n)}%`);

function nodeInfo(node, data) {
  const r = node.readings;
  const here = data.items.filter((i) => i.runs?.nodes.includes(node.name));
  return [
    rows([["Temperature", r.temp_c === null ? "no reading" : `${Math.round(r.temp_c)} °C`],
      ["CPU", percent(r.cpu_pct)], ["Memory", percent(r.mem_pct)], ["Disk", percent(r.disk_pct)]]),
    element("h3", "Apps on this node"),
    rows(here.map((i) => [i.name, i.state === "up" ? (i.runs.keeps_data ? "stays here" : "can move") : i.detail, i.state])),
    linkButton("Open the Nodes page", "#nodes"),
  ];
}

function whenItStops(runs) {
  if (runs.keeps_data) return `It waits for ${runs.nodes.join(", ")}, because its data is stored there.`;
  return runs.nodes.length > 1 ? "The copy on the other node keeps running." : "It starts again on another node.";
}

function appInfo(app, data) {
  const parts = [];
  const facts = [["Namespace", app.namespace]];
  if (app.runs) {
    const nodes = app.runs.nodes.join(", ");
    facts.unshift(["Runs on", nodes]);
    facts.push(["Pods", app.runs.pods], ["Memory", `${app.runs.memory_mb} MB`], ["Restarts", app.runs.restarts]);
    parts.push(rows(facts), element("h3", "If this node stops"), element("p", whenItStops(app.runs)));
  } else {
    parts.push(rows(facts));
  }
  const lines = connections(data, [app.id]);
  if (lines.length) parts.push(element("h3", "Connections"), rows(lines));
  if (app.ops && data.ops_url) parts.push(linkButton("Restart it in Ops", `${data.ops_url}/#${app.ops}`));
  return parts;
}

function tileInfo(name, items, data) {
  const parts = [rows(items.map((i) => [i.name, i.detail, i.state]))];
  if (name === "sandbox") parts.push(element("p", "Counts and nodes stay hidden here. They would give a drill answer away."));
  const lines = connections(data, [name, ...items.map((i) => i.id)]);
  if (lines.length) parts.push(element("h3", "Connections"), rows(lines));
  const inOps = items.find((i) => i.ops);
  if (inOps && data.ops_url) parts.push(linkButton("Restart it in Ops", `${data.ops_url}/#${inOps.ops}`));
  return parts;
}

function drawInfo(data, tiles, selected) {
  const box = $("info");
  const item = data.items.find((i) => i.id === selected);
  const tile = tiles.find((t) => t.id === selected);
  if (item) {
    const parts = item.kind === "node" ? nodeInfo(item, data) : appInfo(item, data);
    box.replaceChildren(element("h2", item.name), element("p", `${item.state}, ${item.detail}`, `state ${item.state}`), ...parts);
  } else if (tile) {
    box.replaceChildren(element("h2", tile.title), element("p", tile.note, "state"), ...tileInfo(tile.name, tile.items, data));
  } else {
    const everything = [...data.items, ...data.monitors];
    const broken = data.problems.map((id) => everything.find((t) => t.id === id));
    box.replaceChildren(element("h2", broken.length ? "Problems" : data.status === "up" ? "All good" : "No known problems"),
      rows(broken.map((t) => [t.name, t.detail || t.state, t.state])),
      element("p", "Click an app, a node or an area to see more."));
  }
}
```

- `whenItStops` has three answers. What decides which one you see?

## 3.2 The drawing

**Paste, then explain.** Replace the whole file.

**`lab-api/app/map_page/map_iso.js`**

```javascript
"use strict";
// The map. Every node is a platform with its own apps on it. Everything else is a small tile.
// Three steps: work out the platforms, turn cells into pixels, draw from back to front.

const UNIT = 26;                      // pixels for one step along the ground
const WIDTH = 1080;                   // of the whole drawing, for up to three nodes
const NODE = { w: 8.2, d: 5.6 };      // a platform keeps this size. Its blocks shrink instead
const TILE = { w: 3.2, d: 3.2 };
const MANY = 6;                       // above this, names only show on hover, on click, or in trouble
const SVG = "http://www.w3.org/2000/svg";

const TILES = {
  home: { title: "Home network" },
  sandbox: { title: "Sandbox" },
  core: { title: "Azure core" },
  ephemeral: { title: "Azure ephemeral" },
  outside: { title: "Outside services" },
  nowhere: { title: "Not on a node" },  // only there when an app has no pod, or its place is unknown
};

let mapData = null;
let selectedId = null;

function svgPart(name, attributes, text) {
  const part = document.createElementNS(SVG, name);
  for (const [key, value] of Object.entries(attributes)) part.setAttribute(key, value);
  if (text) part.textContent = text;
  return part;
}

// The isometric trick: x runs down to the right, y down to the left, z straight up.
function toScreen(origin, x, y, z = 0) {
  return [origin.x + (x - y) * UNIT, origin.y + ((x + y) * UNIT) / 2 - z];
}

const pathOf = (points) => `M${points.map((p) => p.map((n) => n.toFixed(1)).join(" ")).join("L")}Z`;

// Three faces are enough: the other three point away from you.
function drawBox(parent, origin, x, y, width, depth, bottom, height, extra = "") {
  const at = (px, py, z) => toScreen(origin, px, py, z);
  const [x2, y2, top] = [x + width, y + depth, bottom + height];
  parent.append(
    svgPart("path", { class: `face-left ${extra}`, d: pathOf([at(x, y2, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x, y2, top)]) }),
    svgPart("path", { class: `face-right ${extra}`, d: pathOf([at(x2, y, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x2, y, top)]) }),
    svgPart("path", { class: `face-top ${extra}`, d: pathOf([at(x, y, top), at(x2, y, top), at(x2, y2, top), at(x, y2, top)]) }),
  );
}

// How many columns and rows for this many blocks, on ground that is wide or square.
function gridFor(count, shape) {
  const columns = Math.max(shape === NODE ? 3 : 1, Math.ceil(Math.sqrt(count * (shape.w / shape.d))));
  return { columns, rows: Math.max(shape === NODE ? 2 : 1, Math.ceil(count / columns)) };
}

// The middle of every cell, back to front, and how big a block may be.
function cells(count, shape) {
  const { columns, rows } = gridFor(count, shape);
  const [w, d] = [(shape.w - 0.4) / columns, (shape.d - 0.4) / rows];
  const spots = Array.from({ length: count }, (_, i) => ({
    x: 0.2 + ((i % columns) + 0.5) * w, y: 0.2 + (Math.floor(i / columns) + 0.5) * d,
  }));
  return { spots, size: Math.min(1.25, Math.min(w, d) * 0.6) };
}

function tileNote(name, items) {
  const count = {};
  for (const i of items) count[i.state] = (count[i.state] || 0) + 1;
  if (name === "sandbox") return items[0].detail;
  return Object.entries(count).map(([state, n]) => `${n} ${WORDS[state] || state}`).join(", ");
}

function layOut(data) {
  const nodes = data.items.filter((i) => i.kind === "node");
  const apps = data.items.filter((i) => i.kind === "deployment");
  const byTile = {
    home: data.items.filter((i) => i.kind === "device"),
    sandbox: apps.filter((i) => i.namespace === "sandbox"),
    core: data.items.filter((i) => i.area === "core"),
    ephemeral: data.items.filter((i) => i.area === "ephemeral"),
    outside: data.items.filter((i) => i.area === "outside"),
    nowhere: apps.filter((i) => i.namespace !== "sandbox" && !i.runs?.nodes.some((n) => nodes.some((m) => m.name === n))),
  };

  const step = 360;
  const platforms = nodes.map((node, n) => ({
    id: node.id, title: node.name, node, shape: NODE, items: apps.filter((i) => i.runs?.nodes.includes(node.name)),
    origin: { x: 4 + n * step + NODE.d * UNIT, y: 64 }, left: 4 + n * step,
  }));
  const shown = Object.entries(byTile).filter(([, items]) => items.length > 0);
  const width = Math.max(WIDTH, nodes.length * step, shown.length * 200);
  const gap = width / Math.max(5, shown.length);
  const tiles = shown.map(([name, items], n) => ({
    id: `tile/${name}`, name, title: TILES[name].title, note: tileNote(name, items), shape: TILE, items,
    origin: { x: 4 + n * gap + TILE.d * UNIT, y: 322 }, left: 4 + n * gap,
  }));
  return { platforms, tiles, width };
}

// A thing you can click or reach with Tab.
function clickable(id, label, className) {
  const group = svgPart("g", {
    class: `${className}${id === selectedId ? " selected" : ""}`, "data-id": id,
    role: "button", tabindex: "0", "aria-pressed": id === selectedId, "aria-label": label,
  });
  group.append(svgPart("title", {}, label));
  group.addEventListener("click", () => select(id));
  group.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    select(id);
  });
  return group;
}

function drawGround(svg, slab, note, className) {
  const group = clickable(slab.id, `${slab.title}, ${note}`, `slab ${className}`);
  drawBox(group, slab.origin, 0, 0, slab.shape.w, slab.shape.d, -9, 9);
  const foot = slab.origin.y + ((slab.shape.w + slab.shape.d) * UNIT) / 2;
  const y = slab.node ? foot - 18 : foot + 30;
  group.append(
    svgPart("text", { class: "title", x: slab.left, y }, slab.title),
    svgPart("text", { class: "note", x: slab.left, y: y + 19 }, note),
  );
  svg.append(group);
}

const shorten = (name) => (name.length > 19 ? `${name.slice(0, 18)}…` : name);

// Blocks with a name you can click. Returns the names, to draw later on top of everything.
function drawApps(svg, platform, tops) {
  const { spots, size } = cells(platform.items.length, NODE);
  const many = platform.items.length > MANY;
  const blocks = platform.items.map((item, n) => ({ item, ...spots[n] })).sort((a, b) => a.x + a.y - (b.x + b.y));
  return blocks.map(({ item, x, y }) => {
    const group = clickable(item.id, `${item.name}, ${item.detail}`, `block home ${item.state}`);
    const base = item.runs.keeps_data ? 6 : 0;
    if (base) drawBox(group, platform.origin, x - size / 2, y - size / 2, size, size, 0, base, "keeps");
    drawBox(group, platform.origin, x - size / 2, y - size / 2, size, size, base, 20 - base);
    svg.append(group);

    const [cx, cy] = toScreen(platform.origin, x, y, 20);
    if (!tops[item.id]) tops[item.id] = [cx, cy];
    const quiet = many && item.state === "up" && item.id !== selectedId;
    const name = svgPart("text", { class: `name ${item.state}${quiet ? " quiet" : ""}${item.id === selectedId ? " selected" : ""}`, x: cx, y: cy - size * 13 - 9 }, shorten(item.name));
    group.addEventListener("mouseenter", () => name.classList.add("hover"));
    group.addEventListener("mouseleave", () => name.classList.remove("hover"));
    return name;
  });
}

function drawTileBlocks(svg, tile) {
  const { spots, size } = cells(tile.items.length, TILE);
  const height = tile.items.length === 1 ? 20 : 12;
  const area = tile.name === "sandbox" || tile.name === "nowhere" ? "home" : tile.name;
  tile.items.map((item, n) => ({ item, ...spots[n] })).sort((a, b) => a.x + a.y - (b.x + b.y)).forEach(({ item, x, y }) => {
    const group = svgPart("g", { class: `block ${area} ${item.state}` });
    drawBox(group, tile.origin, x - size / 2, y - size / 2, size, size, 0, height);
    svg.append(group);
  });
}

// Only the lines of the thing you clicked. Down through the gap between the rows, or over the top.
function drawLines(svg, data, tops) {
  if (!selectedId) return;
  const inTile = (id) => mapTiles.find((t) => t.name === id || t.items.some((i) => i.id === id))?.id;
  const endOf = (id) => (tops[id] ? id : inTile(id));
  for (const line of data.lines.filter((l) => l.state !== "missing")) {
    const [from, to] = [endOf(line.from), endOf(line.to)];
    if (!from || !to || from === to || (from !== selectedId && to !== selectedId)) continue;
    const [[x1, y1], [x2, y2]] = [tops[from], tops[to]];
    const turn = Math.sign(x2 - x1) * Math.min(14, Math.abs(x2 - x1) / 2);
    const lane = 284; // the empty space between the platforms and the tiles
    const high = Math.min(y1, y2) - 75;
    const path = y1 > lane || y2 > lane
      ? `M${x1} ${y1}V${lane + (y1 > lane ? 14 : -14)}Q${x1} ${lane} ${x1 + turn} ${lane}H${x2 - turn}Q${x2} ${lane} ${x2} ${lane + (y2 > lane ? 14 : -14)}V${y2}`
      : `M${x1} ${y1}C${x1} ${high} ${x2} ${high} ${x2} ${y2}`;
    svg.append(
      svgPart("path", { class: "line-halo", d: path }),
      svgPart("path", { class: `line ${line.state}`, d: path }),
      svgPart("circle", { class: "line-end", cx: x2, cy: y2, r: 5 }),
    );
  }
}

let mapTiles = [];

function drawMap(data) {
  mapData = data;
  const focused = document.activeElement?.getAttribute("data-id");
  const { platforms, tiles, width } = layOut(data);
  mapTiles = tiles;
  const svg = svgPart("svg", { viewBox: `0 0 ${width} 520`, role: "group", "aria-label": "Lab map" });
  const tops = {}; // id -> where its lines start
  const names = [];

  for (const p of platforms) {
    const r = p.node.readings;
    const bad = p.items.filter((i) => i.state === "down" || i.state === "warn").length;
    const parts = [p.node.state === "up" ? (r.temp_c === null ? "" : `${Math.round(r.temp_c)} °C`) : p.node.detail,
      `${p.items.length} apps`, bad ? `${bad} in trouble` : ""];
    drawGround(svg, p, parts.filter(Boolean).join(", "), `home ${p.node.state}`);
    names.push(...drawApps(svg, p, tops));
  }
  for (const t of tiles) {
    drawGround(svg, t, t.note, t.name === "sandbox" || t.name === "nowhere" ? "home" : t.name);
    drawTileBlocks(svg, t);
    tops[t.id] = toScreen(t.origin, TILE.w / 2, TILE.d / 2, 16);
  }
  drawLines(svg, data, tops);
  svg.append(...names);
  $("map-scroll").replaceChildren(svg);
  drawInfo(data, tiles, selectedId);

  const missing = data.lines.filter((l) => l.state === "missing").map((l) => `${l.from} → ${l.to}`);
  $("map-missing").textContent = missing.length ? `Not drawn, because one end was not found: ${missing.join(", ")}` : "";
  if (focused) [...svg.querySelectorAll("[data-id]")].find((b) => b.getAttribute("data-id") === focused)?.focus({ preventScroll: true });
}

function select(id) {
  selectedId = id === selectedId ? null : id;
  drawMap(mapData);
}
```

- `gridFor` replaces the `cellOf` you wrote for the old map. What does it do that `cellOf` could not?
- An app runs, but Prometheus has no place for it. Where does it show up?

**Paste.** Replace the whole file.

**`lab-api/app/map_page/map_iso.css`**

```css
/* The map, the info box and the Nodes page. Colors come from map_page.css. */
#map-view { display: grid; grid-template-columns: 300px minmax(0, 1fr); gap: 20px 32px; align-items: start; }
#map-scroll { overflow-x: auto; }
#map-scroll svg { display: block; width: 100%; min-width: 860px; height: auto; }
#map-notes { grid-column: 1 / -1; color: var(--muted); font-size: 14px; }
#map-missing { margin-left: 20px; color: var(--warn); }
.key::before { content: ""; display: inline-block; width: 12px; height: 12px; margin-right: 8px; background: var(--core); vertical-align: -1px; }
@media (max-width: 900px) { #map-view { grid-template-columns: minmax(0, 1fr); } }

/* Which color each area uses */
.home { --top: var(--home-top); --left: var(--home-left); --right: var(--home-right); --ink: var(--home); }
.core { --top: var(--hollow); --left: var(--hollow); --right: var(--hollow); --ink: var(--core); }
.ephemeral { --top: var(--hollow); --left: var(--hollow); --right: var(--hollow); --ink: var(--eph); }
.outside { --top: var(--out); --left: var(--out-left); --right: var(--out-right); --ink: var(--out); }
.slab.home { --top: var(--home-slab); --left: var(--home-side); --right: var(--home-side); }
.slab.core { --top: var(--core-slab); --left: var(--core-side); --right: var(--core-side); }
.slab.ephemeral { --top: var(--eph-slab); --left: var(--eph-side); --right: var(--eph-side); }
.slab.outside { --top: var(--out-slab); --left: var(--out-side); --right: var(--out-side); }
.face-top { fill: var(--top); }
.face-left { fill: var(--left); }
.face-right { fill: var(--right); }
.block .face-top.keeps { fill: var(--core); }
.block .face-left.keeps { fill: var(--core-left); }
.block .face-right.keeps { fill: var(--core-right); }

/* States. They come after the area colors, so they win. */
.block.warn { --top: var(--warn); --left: var(--warn-left); --right: var(--warn-right); }
.block.down { --top: var(--down); --left: var(--down-left); --right: var(--down-right); }
.block.maintenance path, .slab.maintenance path { stroke: var(--maintenance); stroke-width: 2; }
.block.unknown path { opacity: 0.4; }
.block.off path, .block.planned path { fill: var(--empty); stroke: var(--muted); stroke-dasharray: 4 4; }
.block.not-connected path { stroke: var(--ink); stroke-width: 1.4; }
.slab.down { --ink: var(--down); }
.slab.warn { --ink: var(--warn); }
.slab.ephemeral path { stroke: var(--eph); stroke-width: 0.8; stroke-dasharray: 7 6; }

/* Things to click */
.block[role], .slab { cursor: pointer; outline: none; }
.block[role]:hover path, .block:focus-visible path, .slab:hover .face-top, .slab:focus-visible .face-top { stroke: #fff; stroke-width: 1.5; stroke-dasharray: none; }
.slab.selected .title { fill: var(--accent); }

/* Text gets an outline in the background color, so it stays readable on top of anything. */
#map-scroll text { fill: var(--text); paint-order: stroke; stroke: var(--bg); stroke-width: 4px; stroke-linejoin: round; }
#map-scroll .title { fill: var(--ink); font-size: 21px; }
#map-scroll .note { fill: var(--muted); font-size: 13px; }
#map-scroll .name { font-size: 13px; font-weight: 600; text-anchor: middle; pointer-events: none; }
#map-scroll .name.down { fill: var(--down); }
#map-scroll .name.warn { fill: var(--warn); }
#map-scroll .name.quiet { display: none; }
#map-scroll .name.hover { display: inline; }
#map-scroll .name.selected { fill: var(--on-accent); stroke: var(--accent); stroke-width: 8px; }

.line, .line-halo { fill: none; pointer-events: none; }
.line { stroke: #fff; stroke-width: 2.5; }
.line.planned { stroke-dasharray: 3 7; }
.line-halo { stroke: var(--bg); stroke-width: 6; opacity: 0.7; }
.line-end { fill: #fff; pointer-events: none; }

/* The info box */
#info, .card { display: flex; flex-direction: column; gap: 14px; padding: 20px 22px; background: var(--panel); border-radius: 3px; }
#info h3 { margin: 4px 0 -6px; font-size: 15px; }
#info > p { color: var(--muted); }
.state { margin-top: -12px; color: var(--muted); }
#info > .state.down, .card > .state.down { color: var(--down); }
#info > .state.warn, .card > .state.warn { color: var(--warn); }
.rows { display: grid; gap: 7px; }
.rows li { display: flex; justify-content: space-between; gap: 14px; }
.rows li > :last-child { color: var(--muted); text-align: right; }
.rows li > .down { color: var(--down); }
.rows li > .warn { color: var(--warn); }
.button { padding: 11px; border-radius: 2px; background: var(--accent); color: var(--on-accent); font-weight: 600; text-align: center; text-decoration: none; }

/* The Nodes page */
#nodes-view { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(360px, 100%), 1fr)); gap: 20px; }
.card { justify-content: flex-start; }
.big { font-size: 30px; line-height: 1; }
.chart { width: 100%; height: 80px; }
.chart path { fill: none; vector-effect: non-scaling-stroke; }
.chart .curve { stroke: var(--home); stroke-width: 2; }
.chart .limit { stroke: var(--warn); stroke-dasharray: 4 5; }
.hint { margin-top: -8px; color: var(--muted); font-size: 13px; }
.meter p { display: flex; justify-content: space-between; margin-bottom: 5px; font-size: 14px; }
progress { display: block; width: 100%; height: 8px; border: 0; background: var(--rule); appearance: none; }
progress::-webkit-progress-bar { background: var(--rule); }
progress::-webkit-progress-value { background: var(--home); }
progress::-moz-progress-bar { background: var(--home); }
table { width: 100%; border-collapse: collapse; font-size: 14px; }
th, td { padding: 8px 8px 8px 0; border-top: 1px solid var(--rule); text-align: left; }
th { border: 0; color: var(--muted); font-weight: 400; }
td { overflow-wrap: anywhere; }
tr.down td:last-child { color: var(--down); }
tr.warn td:last-child { color: var(--warn); }
```

## 3.3 Hook it up

Three small edits.

**`lab-api/app/map_page/map_page.html`**: directly below the line with `map_page.css`, add the first line. Directly below the line with `map_bar.js`, add the other two.

```html
  <link rel="stylesheet" href="/map_iso.css">
```

```html
  <script src="/map_info.js" defer></script>
  <script src="/map_iso.js" defer></script>
```

**`lab-api/app/map_page/map_page.js`**: at the end of `draw`, change `[drawBar]` to `[drawBar, drawMap]`.

**`lab-api/app/overview.py`**: replace the line with the file names with these two:

```python
    "map_page.css", "map_page.js", "map_bar.js", "map_iso.css", "map_iso.js",
    "map_info.js")}
```

## 3.4 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py
```

**Expect:** 91 tests pass, and `http://localhost:8000` opens on the map.

- Three platforms with their apps. A colored base means its data is stored on that node.
- Five tiles below: Home network, Sandbox, Azure core, Azure ephemeral and Outside services.
- Click `uptime-kuma`. A white line goes to Outside services, and the info box says where it runs and what happens if that node stops.
- Click a node's name, then Azure ephemeral, then Sandbox. Everything has an info box now.

Stop it, and try the crowded lab:

```powershell
python preview.py many
```

**Predict:** do the platforms get bigger? **Expect:** no. The blocks shrink and the names hide. Point at a block to see its name.

```powershell
python preview.py busy
```

**Expect:** the info box starts with the four problems. `homepage` is red and its name stands out. pi-node3 has a cyan edge, because someone cordoned it.

## 3.5 Break it on purpose

```powershell
python preview.py silent
```

**Predict:** Prometheus has never answered. Where do the apps go?

**Expect:** the platforms are empty, and a sixth tile says **Not on a node**. The apps themselves are still up, because Kubernetes answers for that. On the real page, the last known places stay when Prometheus goes silent later on.

Ctrl+C, then commit:

```powershell
cd ..
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.js
git add lab-api/app/map_page/map_info.js
git add lab-api/app/map_page/map_iso.js
git add lab-api/app/map_page/map_iso.css
git status --short
git commit -m "Live map v2: platforms, tiles and the info box"
cd lab-api
```

**Session 3 done:** the map from the canvas, on your PC.

---

# Session 4: nodes, lines and Ops

## 4.1 The Nodes page

**Paste, then explain.** New file.

**`lab-api/app/map_page/map_nodes.js`**

```javascript
"use strict";
// The Nodes page: one card per node, with its last 24 hours and the apps on it.

const WARN_C = 75; // TEMP_WARN_C in overview_core.py
const CHART = { low: 30, high: 85, width: 300, height: 80 }; // degrees at the bottom and top, and pixels

function temperatureChart(points) {
  const y = (celsius) => CHART.height - ((celsius - CHART.low) / (CHART.high - CHART.low)) * CHART.height;
  const x = (n) => (n * CHART.width) / Math.max(1, points.length - 1);
  const svg = svgPart("svg", {
    class: "chart", viewBox: `0 0 ${CHART.width} ${CHART.height}`, preserveAspectRatio: "none", role: "img",
    "aria-label": `Temperature, last 24 hours: ${Math.min(...points)} to ${Math.max(...points)} degrees`,
  });
  svg.append(
    svgPart("path", { class: "limit", d: `M0 ${y(WARN_C)}H${CHART.width}` }),
    svgPart("path", { class: "curve", d: `M${points.map((c, n) => `${x(n).toFixed(1)} ${y(c).toFixed(1)}`).join("L")}` }),
  );
  return svg;
}

function meter(label, value) {
  const box = element("div", "", "meter");
  const bar = document.createElement("progress");
  bar.max = 100;
  bar.value = value ?? 0;
  bar.setAttribute("aria-label", label);
  const head = element("p");
  head.append(element("span", label), element("span", percent(value)));
  box.append(head, bar);
  return box;
}

function appTable(apps) {
  const table = element("table");
  const head = table.createTHead().insertRow();
  for (const text of ["App", "Memory", "Restarts", "If the node stops"]) head.append(element("th", text));
  const body = table.createTBody();
  for (const app of apps) {
    const line = body.insertRow();
    line.className = app.state;
    const end = app.runs.keeps_data ? "waits here" : "moves";
    for (const text of [app.name, `${app.runs.memory_mb} MB`, String(app.runs.restarts), app.state === "up" ? end : app.detail]) {
      line.insertCell().textContent = text;
    }
  }
  return table;
}

function nodeCard(node, data) {
  const r = node.readings;
  const card = element("section", "", `card ${node.state}`);
  const old = r.state === "ok" ? "" : " (old reading)";
  card.append(
    element("h2", node.name), element("p", `${node.state}, ${node.detail}`, `state ${node.state}`),
    element("p", r.temp_c === null ? "No reading" : `${Math.round(r.temp_c)} °C${old}`, "big"),
  );
  if (r.temp_24h.length > 1) card.append(temperatureChart(r.temp_24h), element("p", `Last 24 hours. Warns at ${WARN_C} °C`, "hint"));
  card.append(meter("CPU", r.cpu_pct), meter("Memory", r.mem_pct), meter("Disk", r.disk_pct));
  card.append(appTable(data.items.filter((i) => i.runs?.nodes.includes(node.name))));
  return card;
}

function drawNodes(data) {
  $("nodes-view").replaceChildren(...data.items.filter((i) => i.kind === "node").map((n) => nodeCard(n, data)));
}
```

- `WARN_C` repeats a number that lives in Python. What goes wrong if you only change one of them?

Hook it up, the same way as before.

**`lab-api/app/map_page/map_page.html`**: directly below the line with `map_iso.js`, add:

```html
  <script src="/map_nodes.js" defer></script>
```

**`lab-api/app/map_page/map_page.js`**: change `[drawBar, drawMap]` to `[drawBar, drawMap, drawNodes]`.

**`lab-api/app/overview.py`**: in the last of the file names, change `"map_info.js")}` to `"map_info.js", "map_nodes.js")}`.

## 4.2 Ops shows what you came for

The button opens Ops with the app's name at the end of the address. Ops now puts a yellow frame around that app.

**`lab-api/app/ops.html`**: two edits.

1. Below the line `button:disabled{opacity:.5}`, add:

```css
.picked{outline:2px solid #ffd76a}
```

2. Replace the line that starts with `return row(v.name, state,` with these three:

```javascript
      const r = row(v.name, state, v.problem ? "bad" : v.settled ? "" : "warn", b);
      if (location.hash === "#" + v.name) r.classList.add("picked"); // the live map links here
      return r;
```

## 4.3 You write 3: three lines

**`k8s/map/map.yaml`**: two changes in `lines:`.

First, the fix we talked about. The agent posts to Discord, not Foundry. Replace the line with `label: likely cause` with:

```yaml
  - { from: cronjob/triage/triage, to: discord, label: likely cause }
```

Then add this at the end, and replace each `____` with a whole line:

```yaml
  - { from: deployment/homepage/homepage, to: deployment/pulse/lab-api, label: reads status }
  - ____   # 1
  - ____   # 2
  - ____   # 3
```

| Blank | From | To | Label |
|---|---|---|---|
| 1 | homepage | uptime-kuma | `reads checks` |
| 2 | map-api | Prometheus | `reads metrics` |
| 3 | map-api | uptime-kuma | `reads checks` |

The ids are `deployment/<namespace>/<name>`. Your list page has both. If your last line still ends in `# 3`, you can remove that.

## 4.4 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py
```

**Expect:**

- 91 tests pass. They fail while a `____` is left in the YAML.
- **Nodes** has three cards: temperature with a 24-hour line, CPU, memory, disk, and the apps.
- Click `homepage` on the map: two lines, and **Restart it in Ops**.
- Click `grafana`: no Ops button, because Ops can't restart it yet.
- No yellow text saying "Not drawn".

Ctrl+C, then commit:

```powershell
cd ..
git add lab-api/app/ops.html
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.js
git add lab-api/app/map_page/map_nodes.js
git add k8s/map/map.yaml
git status --short
git commit -m "Live map v2: Nodes page, more lines, and the way to Ops"
```

**Session 4 done:** everything, with made-up data.

---

# Session 5: ship it

These commands run from the repo root.

## 5.1 Is 0.1.11 free? (node2)

`main` is on 0.1.10, and 0.1.11 is only a plan in `docs/week-06.md`. Check the registry itself:

```bash
IMG=wakethelight/lab-api
TOKEN=$(curl -s "https://ghcr.io/token?scope=repository:$IMG:pull" | grep -o '"token":"[^"]*"' | cut -d'"' -f4)
curl -s -H "Authorization: Bearer $TOKEN" "https://ghcr.io/v2/$IMG/tags/list?n=1000" | tr ',' '\n' | grep '"0\.'
```

**Expect:** 0.1.10 is the highest. **If 0.1.11 is there**, or you did Week 6 Session 3 first, use the next free number everywhere below and skip the renumbering in 5.2.

## 5.2 The version, and the link to Ops (PC)

**`k8s/lab-api-image/kustomization.yaml`**: change the last line.

```yaml
    newTag: "0.1.11"
```

**`k8s/map/map-api.yaml`**: directly above the line `- name: MAP_FILE`, add:

```yaml
            - name: OPS_URL           # only a link. The map itself can't change anything
              value: https://ops.tail1e129f.ts.net
```

Week 6 moves up one. Run this **once**:

```powershell
$path = Join-Path (Get-Location) "docs\week-06.md"
$text = [IO.File]::ReadAllText($path)
$text = $text.Replace("0.1.12", "0.1.13").Replace("0.1.11", "0.1.12")
$text = $text.Replace("0.1.10 before you start", "0.1.11 before you start").Replace("same as 0.1.10", "same as 0.1.11")
[IO.File]::WriteAllText($path, $text)
git diff --stat docs/week-06.md
```

**Expect:** 10 lines changed.

```powershell
python scripts\check_lab_api_version.py origin/main
git grep -n --untracked "____" -- k8s lab-api
```

**Expect:** `OK, everything that follows lab-api is on 0.1.11`, and nothing from the second line.

## 5.3 Pull request

```powershell
git add k8s/lab-api-image/kustomization.yaml
git add k8s/map/map-api.yaml
git add docs/week-06.md
git status --short
git commit -m "Live map v2 (lab-api 0.1.11)"
git push -u origin lab/map-v2
gh pr create --fill
gh pr checks --watch
```

**Predict:** `versions` and `test` are green, and `image` is skipped. Then:

```powershell
gh pr merge --squash --delete-branch
gh run watch
```

Pick the `lab-api` run on `main`, and **wait for `image` to go green.**

## 5.4 Deploy (node2)

```bash
cd ~/homelab-wake1 && git pull   # or wherever your clone is
for app in pulse ops map triage; do bash k8s/$app/apply.sh --release || break; done
```

**Expect:** four times `releasing ...0.1.10 -> ...0.1.11`.

## 5.5 Open it

`https://maps.tail1e129f.ts.net`

**Predict:** which node has the most apps?

**Expect:**

- Your real apps on their real nodes. Compare one with `kubectl get pods -A -o wide`.
- The apps with a colored base are the ones that can't move.
- No **Not on a node** tile. If it is there, the info box names the apps. If it holds all of them, look at `pod places` under Data sources.
- Click `uptime-kuma`, then **Restart it in Ops**. Ops opens with a yellow frame around `kuma`. Restarting it is up to you.

## 5.6 Watch an app move (node2)

This is what the old map could not show. Pick an app with "It starts again on another node" in its info box, such as headlamp, and note its node. Then, with that node's name in place of `pi-node1`:

```bash
kubectl cordon pi-node1
kubectl -n headlamp rollout restart deploy/headlamp
kubectl -n headlamp rollout status deploy/headlamp
```

**Predict:** what color does the node get, and how long until the block moves?

**Expect:** the node gets a cyan edge within a minute, and the block moves to another platform within about two. For a moment you may see it on both, because Kubernetes starts the new pod before it stops the old one. Undo it:

```bash
kubectl uncordon pi-node1
```

The app stays where it is now. Kubernetes doesn't move pods back by itself.

## If something goes wrong

| You see | Likely cause | Do this |
|---|---|---|
| Only the list shows, or the map is empty | An error in one of the scripts | F12, Console. The first red line names the file |
| All apps are under "Not on a node" | kube-state-metrics or Prometheus is silent | Run the first query from 1.1 again |
| An app has no memory, only 0 MB | Prometheus has no container metrics for it yet | Wait two minutes after a restart |
| CPU looks far too high | Prometheus started less than 5 minutes ago | Wait. The query looks back 5 minutes |
| No Ops button anywhere | `OPS_URL` is missing | Check the edit in `map-api.yaml`, step 5.2 |
| Your CSS or JavaScript edit doesn't show | The page is still the old one | Reload the browser. After a Python edit, restart the preview |

**Rolling back:** set `newTag` to `0.1.10`, merge, then `apply.sh --release`. The next release after that is 0.1.12, never 0.1.11 again.

## Done when

- [ ] Every app is on the right platform
- [ ] An app that moved shows up on its new node by itself
- [ ] The sandbox shows no node and no counts
- [ ] A click on the map takes you to the right app in Ops
- [ ] All three pieces are your own

## Close out (PC)

Three items for section J of `OVERFLOW.md`, below J13. The last two are what we left for later:

```markdown
- [x] **J14. Live map, part 4: version 2** · L · free
  - **TL;DR:** Guide: `docs/live-map/build-4-map-v2.md`. Apps on the node they run on, an info box, a bar with the state of the lab, a Nodes page, and a link to Ops.
  - **Done when:** An app that moves to another node moves on the map.
- [ ] **J15. Live map: Jobs, Connections and Azure pages** · L · free · after J14, Azure after J11
  - **TL;DR:** Guide: `docs/live-map/build-5-pages.md`. The three pages from the canvas mockup. Jobs shows seven days for each CronJob, and first needs a check that Prometheus keeps that history. Connections draws each path in `map.yaml` as its own row. Azure shows cost and session state once J11 can sign in.
  - **Done when:** Jobs, Connections and Azure each have a page.
- [ ] **J16. Ops console, version 2** · L · free · after J14
  - **TL;DR:** Guide: `docs/ops/build-2-more-actions.md`. See and do more: restart seven apps, show recent events and logs of one app, cordon a node, start a job by hand. Draining stays in the terminal. Same colors as the map. Each action has a narrow permission and an audit line.
  - **Done when:** You fix a real problem from the map without opening a terminal.
```

Lines for your log, if they fit:

```markdown
- Live map version 2 is live (lab-api 0.1.11): every app sits on the node it runs on, and a click shows what happens if that node stops.
- kube-state-metrics turns Kubernetes facts into metrics, so Prometheus can answer "which pod is where". The map got that without any new permission.
- An empty answer is not the same as "nothing there". If Prometheus lists no pods at all, the map treats it as silence.
- Pods don't move back after `uncordon`. Kubernetes only chooses a node when a pod starts.
```

```powershell
git switch main
git pull
git switch -c lab/closeout-map-v2
git add OVERFLOW.md docs/learning/learning-week-05.md
git commit -m "Close out live map version 2"
git push -u origin lab/closeout-map-v2
gh pr create --fill
```

If you log this somewhere else, change that path. Then tell me it is live, and I'll update `CLAUDE-CONTEXT.md`, `design.md` and the live map README.

---

# Answers

Stop here if you have not tried yet.

## You write 1

**`lab-api/app/overview_core.py`**, the functions `app_name` and `where_it_runs`

```python
def app_name(replicaset: str) -> str:
    """A Deployment named web makes ReplicaSets named web-7d9f8c6b5. Give back web."""
    return replicaset.rsplit("-", 1)[0]


def where_it_runs(pods: list[dict]) -> dict:
    """Pods grouped by app: {("kuma", "uptime-kuma"): {"nodes": ["pi-node2"], "pods": 1, ...}}."""
    apps = {}
    for p in pods:
        key = (p["namespace"], app_name(p["replicaset"]))
        app = apps.setdefault(key, {"nodes": [], "pods": 0, "memory_mb": 0, "restarts": 0, "keeps_data": False})
        app["pods"] += 1
        app["memory_mb"] += p["memory_mb"]
        app["restarts"] += p["restarts"]
        if p["keeps_data"]:
            app["keeps_data"] = True
        if p["node"] not in app["nodes"]:
            app["nodes"].append(p["node"])
            app["nodes"].sort()
    return apps
```

## You write 2

**`lab-api/app/overview.py`**, the line in `QUERIES`

```python
    "mem_pct": "max by (node) (100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes))",
```

`avg by (node)` or `sum by (node)` works as well, because each node has one value.

## You write 3

**`k8s/map/map.yaml`**

```yaml
  - { from: deployment/homepage/homepage, to: deployment/kuma/uptime-kuma, label: reads checks }
  - { from: deployment/map/map-api, to: deployment/monitoring/prometheus-server, label: reads metrics }
  - { from: deployment/map/map-api, to: deployment/kuma/uptime-kuma, label: reads checks }
```

## The questions

- **1.3, namespace and name:** you have two apps called `web`. With only the name, they would be added up as one.
- **1.3, checked twice:** the query and the code can change at different times. If someone edits the query one day, the second check still keeps the drill answer hidden. A test guards each of them.
- **1.4, no pods at all:** map-api is a pod itself. If it can ask, at least one pod exists, so an empty answer means that kube-state-metrics is silent.
- **1.4, `unless`:** pods that are finished or failed. They stay listed for a while, and would put an app on a node it already left.
- **1.6, the sandbox:** only `sandbox`, without a node.
- **2.2, the destroy time:** GitHub runs it in UTC. In winter that is 11:23 PM, and in summer 12:23 AM. The bar works it out for today.
- **2.2, private window:** it still switches, but forgets your choice when you close it.
- **2.4, busy:** Apps is red, with homepage and web down. Nodes and Jobs are yellow. Kuma checks are fine.
- **3.1, three answers:** first whether the app keeps data on the node, then whether it has a copy on another node.
- **3.2, `gridFor`:** `cellOf` had a fixed number of columns, so the area grew. `gridFor` picks the columns from the number of blocks, so the ground keeps its size.
- **3.2, no place:** on the tile "Not on a node". It never disappears silently.
- **4.1, `WARN_C`:** the dashed line and the yellow color would no longer agree. The state still comes from Python, so the line would be the wrong one.
- **5.6, the color:** a cyan edge, for maintenance. It is not a problem, because you did it on purpose.
