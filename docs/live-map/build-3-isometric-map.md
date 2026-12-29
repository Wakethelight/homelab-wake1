# Live map, part 3: the isometric map (OVERFLOW J10)

The same data as the list page, drawn as blocks on four areas: home, Azure core, Azure ephemeral and outside services. Planned things are grey outlines, and lines show what talks to what. A new Deployment gets a block by itself.

- **Time:** four sessions of about an hour. Sessions 1 to 3 run on your PC with made-up data, so you see each step before anything ships. Session 4 puts it on the Pis.
- **Cost:** free. Nothing in this part talks to Azure.
- **Ships as:** lab-api **0.1.10**. Only Session 4 changes the version. Week 6 moves up one number (step 4.2).
- **You write three pieces:** a Python function (1.4), a JavaScript function (2.3) and three lines of YAML (3.3). Answers are at the bottom.

| Session | You end with |
|---|---|
| 1. The data | The list page with Azure, outside services and pi-gw on it |
| 2. The blocks | The map, without lines |
| 3. The lines | The finished map, on your PC |
| 4. Ship it | The real lab on `https://maps.tail1e129f.ts.net` |

## What was tested, and what was not

- **Tested:** I followed this guide from a fresh copy of `main` (commit `09f50c0`), with the blanks filled in. All 81 tests pass with your pinned packages. I looked at the page in Chrome at 1920, 1440 and phone width: healthy, with four problems, with sources silent, and after losing contact.
- **Tested against a real Kubernetes 1.37.0 API server:** `apply.sh`'s guard and `kubectl apply -k`, going from 0.1.9 to 0.1.10. Signed in as `map-reader`, a new Deployment showed up, changed state and disappeared.
- **Not tested:** pods starting on your Pis, the image build, your real Kuma and Prometheus with this version, and Windows itself. I ran the Week 6 renumbering in PowerShell 7 on Linux, not in 5.1.

## Design

**One page or two?** One page with a Map and List switch. Both views draw the same answer from one request, so they can't disagree. The map opens on a wide screen, the list on a narrow one, and `/#map` and `/#list` can be bookmarked.

**Where does `map.yaml` live?**

| Option | Good | Bad |
|---|---|---|
| A. Inside the lab-api image | One place for everything | Every new line or planned item needs a new lab-api version and four deploys |
| B. A ConfigMap made from `k8s/map/map.yaml` | Edit, merge, `apply.sh`. No release | One more thing mounted in the pod |

I recommend **B**, and the steps build it. The pod gets the file as a mount, so `map-reader` still has no right to read ConfigMaps, and the sandbox answers stay hidden. If you agree, add a line to ADR 0009. It doesn't need its own.

### What the states mean

| On the map | Meaning |
|---|---|
| Solid color | Found, or checked, and up |
| Yellow, red, cyan edge | Warning, down, maintenance. Same rules as the list |
| Azure outline, "not connected yet" | Built, but nothing asks Azure until J11. It never says up or off |
| Grey dashed outline, "Week 7" | Planned |
| Grey dashed outline, "suspended" or "scaled to 0" | Off on purpose |
| "not checked" | Listed in `map.yaml`, and nothing checks it |

### Three things to know first

1. **Foundry -> Discord is not quite how it works.** I drew the line as you asked. In `triage.py`, though, the agent calls Foundry, gets the answer back, and the agent posts to Discord. Foundry never talks to Discord. If you show the map to someone at work, I would change that line to `from: cronjob/triage/triage`. It is one line in `map.yaml`.
2. **GitHub -> Azure is two lines,** because Azure is two areas. Terraform builds both.
3. **I added two things you didn't list.** pi-gw takes its color from your Kuma monitor `pi-gw SSH`, and Postgres (Week 8) is a planned block at home. Delete either line in `map.yaml` if you don't want it.

**Changes from [design.md](design.md):** `map.yaml` is in `k8s/map/`, not `k8s/pulse/`. A line has no `planned` flag of its own: it is dashed while one of its ends is planned. `built: true` with no Azure source shows "not connected yet" instead of "off".

---

# Session 1: the data

## 1.1 Branch and Python (PC)

From the repo folder:

```powershell
git switch main
git pull
git switch -c lab/map-iso
git status --short
```

**Expect:** only this guide. It comes along to the new branch.

Now a virtual environment, so lab-api's packages stay out of your normal Python. It lives outside the repo:

```powershell
python -m venv $HOME\venvs\lab-api
& $HOME\venvs\lab-api\Scripts\Activate.ps1
python --version
cd lab-api
python -m pip install -r requirements.txt
python -m unittest discover -s tests -t .
```

**Expect:** `(lab-api)` in front of your prompt, Python 3.11 or newer, and `Ran 70 tests ... OK`. One line says `source test failed: StopIteration`. A test does that on purpose.

In a new terminal, run the `Activate.ps1` line again and `cd` into `lab-api`. **Every command in Sessions 1 to 3 runs from `lab-api`.**

## 1.2 What the map can't find by itself

**Paste.** New file. The path is from the repo root, like all paths in this guide.

**`k8s/map/map.yaml`**

```yaml
# What the live map cannot find by itself. Names only, never a secret: the repo is public.
# Edit, merge, then run k8s/map/apply.sh on node2. No new lab-api version needed.
#
# area:  home, core, ephemeral or outside. The order here is the order on the map.
# built: false draws a grey outline with the week. Set it to true in the PR that builds it.
# check: name of a Kuma monitor that decides the color. Without it: "not checked".
# shape: rack, box, tile, router, stack, cubes or pair. Leave it out for a plain box.
items:
  - { id: pi-gw, name: pi-gw, area: home, shape: router, check: pi-gw SSH }
  - { id: postgres, name: Postgres, area: home, shape: stack, built: false, week: 8 }

  - { id: network, name: Hub and spoke, area: core, shape: pair }
  - { id: dns, name: Private DNS, area: core }
  - { id: vault, name: Key Vault, area: core }
  - { id: foundry, name: Foundry, area: core, shape: stack }
  - { id: vault-reader, name: Vault identity, area: core, shape: tile }

  - { id: aks, name: AKS, area: ephemeral, shape: cubes }
  - { id: nva, name: Hub NVA, area: ephemeral, shape: router }
  - { id: test-vm, name: Test VM, area: ephemeral }
  - { id: vault-pe, name: Vault endpoint, area: ephemeral, shape: tile }
  - { id: appgw, name: App Gateway, area: ephemeral, built: false, week: 6 }
  - { id: vpn, name: VPN gateway, area: ephemeral, shape: router, built: false, week: 7 }
  - { id: resolver, name: DNS resolver, area: ephemeral, built: false, week: 7 }
  - { id: foundry-pe, name: Foundry endpoint, area: ephemeral, shape: tile, built: false, week: 7 }
  - { id: apim, name: API Management, area: ephemeral, built: false, week: 8 }

  - { id: discord, name: Discord, area: outside, shape: tile }
  - { id: healthchecks, name: Healthchecks.io, area: outside, shape: tile }
  - { id: tailscale, name: Tailscale, area: outside, shape: router }
  - { id: bitwarden, name: Bitwarden, area: outside }
  - { id: github, name: GitHub, area: outside, shape: stack }

# from and to: an id from above, a whole area (core, ephemeral), or something the map finds:
# deployment/<namespace>/<name> or cronjob/<namespace>/<name>.
# A line is dashed while one of its ends is planned.
lines: []
```

- The Azure items marked as built match your Resource Graph export: Foundry, Key Vault, the managed identity, the DNS zones and the VNets. I left out the smaller things, such as NSGs and the route table, to keep the area readable.
- To move a block, move its line.

## 1.3 The preview

**Paste, then explain.** New file. It runs the real app with made-up answers in place of Kubernetes, Prometheus and Kuma. The Dockerfile only copies `app/`, so it never gets into the image.

**`lab-api/preview.py`**

```python
"""See the map page on your PC with made-up lab data. Not part of the image.

Usage, from the lab-api folder: python preview.py [good | busy | new-app | silent]
Then open http://localhost:8000. Stop it with Ctrl+C. It reads the real k8s/map/map.yaml.
"""

import os
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path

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
CHECKS = ["K3s API (node2)", "K3s API (node3)", "pi-gw SSH", "pi-node1 SSH", "pi-node2 SSH", "pi-node3 SSH"]


def cluster(mode: str) -> dict:
    now = datetime.now(UTC)
    apps = APPS + (["demo/hello-map"] if mode == "new-app" else [])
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
    """Swaps the three network calls for made-up answers. Everything after them is the real app."""
    def silent():
        raise OSError("silent on purpose")

    overview.CLUSTER.fetch = lambda: cluster(mode)
    overview.METRICS.fetch = silent if mode == "silent" else lambda: {
        "pi-node1": {"temp_c": 47.0, "disk_pct": 38.0}, "pi-node2": {"temp_c": 78.0 if mode == "busy" else 52.0, "disk_pct": 44.0},
        "pi-node3": {"temp_c": 45.0, "disk_pct": 35.0}}
    overview.MONITORS.fetch = silent if mode == "silent" else lambda: [
        {"id": n, "name": name, "status": 1} for n, name in enumerate(CHECKS, start=1)]


if __name__ == "__main__":
    chosen = sys.argv[1] if len(sys.argv) > 1 else "good"
    if chosen not in ("good", "busy", "new-app", "silent"):
        sys.exit(__doc__)
    use(chosen)
    uvicorn.run(overview.app, host="127.0.0.1", port=8000, log_level="warning")
```

- Which parts of the page are real in the preview, and which are made up?

## 1.4 The rules

### You write 1: `plan_state`

**Paste** the whole file over the old one, then fill in the three blanks in `plan_state`. Your own `cronjob_state` and `age_text` are in it, unchanged. New are the constants near the top, everything from `plan_state` to `plan_lines`, and the last part of `build`.

`plan_state` decides what to say about something that no source checks. The first match wins, as in `cronjob_state`.

| Blank | Question |
|---|---|
| 1 | `built` is `True` or `False`. What do you write to ask for the opposite? |
| 2 | The state for a planned item. One word, in quotes |
| 3 | Which constant near the top holds the two Azure areas? |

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

def plan_state(built: bool, week: int | None, area: str) -> tuple[str, str]:
    """For things in map.yaml that no source checks. Never claims up or off."""
    if ____ built:
        return ____, f"Week {week}"
    if area in ____:  # nothing asks Azure until J11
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


def build(cluster: dict, metrics: dict, monitors: dict, now: datetime, plan: dict | None = None) -> dict:
    """Each argument is one source: {"ok": bool, "age_seconds": int | None, "value": ...}.

    When a source stops answering, ok is False and value is the last good answer (or None).
    """
    facts = cluster["value"] or {"nodes": [], "deployments": [], "cronjobs": []}
    readings = metrics["value"] or {}
    items = []

    for n in facts["nodes"]:
        r = readings.get(n["name"], {})
        fresh = metrics["ok"] and bool(r)
        temp, disk = r.get("temp_c"), r.get("disk_pct")
        # An old temperature must not turn a node yellow, so only fresh values are judged.
        state = node_state(n["ready"], n["cordoned"], temp if fresh else None, disk if fresh else None)
        items.append(_item("node", n["name"], None, state, readings={
            "state": "ok" if fresh else "unknown", "temp_c": temp, "disk_pct": disk,
            "age_seconds": metrics["age_seconds"]}))

    for d in facts["deployments"]:
        if d["answers"] is None:
            state = deployment_state(d["want"], d["ready"], d["settled"])
        else:
            state = probed_state(d["answers"], d["settled"])
        items.append(_item("deployment", d["name"], d["namespace"], state))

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

- Why is "planned" checked before the area?
- Kubernetes can go silent, and then every item turns `unknown`. Why are the items from `map.yaml` added after that step?

## 1.5 The app reads the file

**Paste.** Replace the whole file. New are `MAP_FILE`, `fetch_plan`, `PLAN`, and a loop at the end that registers the page files. One list now decides what is served, so the 0.1.7 mistake can't come back that way.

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

TIMEOUT_SECONDS = 4
CACHE_SECONDS = 15  # many page views, at most one round of calls every 15 seconds

PROMETHEUS_URL = os.environ.get("PROMETHEUS_URL", "http://prometheus-server.monitoring.svc.cluster.local")
KUMA_URL = os.environ.get("KUMA_URL", "http://uptime-kuma.kuma.svc.cluster.local:3001")
KUMA_SLUGS = os.environ.get("KUMA_SLUGS", "lab,apps,gw").split(",")
MAP_FILE = os.environ.get("MAP_FILE", "/etc/live-map/map.yaml")  # k8s/map/map.yaml, as a ConfigMap
SKIP_NAMESPACES = set(os.environ.get("SKIP_NAMESPACES", "kube-system").split(","))

# Judged by asking the app itself. Some sandbox faults leave every pod Ready.
PROBES = {("sandbox", "web"): "http://web.sandbox.svc.cluster.local/healthz"}

QUERIES = {
    "temp_c": "max by (node) (node_thermal_zone_temp)",
    "disk_pct": 'max by (node) (100 * (1 - node_filesystem_avail_bytes{mountpoint="/"}'
                ' / node_filesystem_size_bytes{mountpoint="/"}))',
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


def fetch_metrics() -> dict:
    """{"pi-node1": {"temp_c": 51.2, "disk_pct": 23.4}, ...}"""
    found: dict[str, dict] = {}
    for key, query in QUERIES.items():
        body = get_json(f"{PROMETHEUS_URL}/api/v1/query?{urlencode({'query': query})}")
        for row in body["data"]["result"]:
            node = row["metric"].get("node")
            if node:
                found.setdefault(node, {})[key] = round(float(row["value"][1]), 1)
    return found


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

app = FastAPI(title="Lab map", docs_url=None, redoc_url=None, openapi_url=None)


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


@app.get("/api/v1/overview")
def overview() -> dict:
    return overview_core.build(CLUSTER.read(), METRICS.read(), MONITORS.read(), datetime.now(UTC), PLAN.read())


# The page: plain files next to this one, in map_page/. Only the paths listed here are served.
PAGE_DIR = Path(__file__).parent / "map_page"
PAGE_FILES = {"/": "map_page.html"} | {f"/{name}": name for name in (
    "map_page.css", "map_page.js")}
PAGE_HEADERS = {
    "Cache-Control": "no-cache",  # after a release, the browser must not keep the old page
    "Content-Security-Policy": "default-src 'self'",  # run only our own files, no inline scripts
}


def page(request: Request) -> FileResponse:
    return FileResponse(PAGE_DIR / PAGE_FILES[request.url.path], headers=PAGE_HEADERS)


for path in PAGE_FILES:  # one list decides what is served, so a file can't be forgotten
    app.get(path)(page)
```

The app now uses PyYAML directly. It is already in `requirements.txt`, because the Kubernetes package needs it. Say so in the short list too, by adding this line at the end:

**`lab-api/requirements.in`**

```text
pyyaml
```

## 1.6 The tests

**Paste.** New file. `PlanState` tests your function, and `RealFile` checks your real `map.yaml` on every pull request.

**`lab-api/tests/test_map_yaml.py`**

```python
"""The rules for map.yaml, and a check of the real file. No cluster needed."""

import unittest
from datetime import UTC, datetime
from pathlib import Path

import yaml

from app.overview_core import build, check_plan, plan_state

MAP_FILE = Path(__file__).resolve().parents[2] / "k8s" / "map" / "map.yaml"
NOW = datetime(2026, 12, 29, 12, 0, tzinfo=UTC)


def source(value, ok=True):
    return {"ok": ok, "age_seconds": 0, "value": value}


def plan(items, lines=()):
    return source(check_plan({"items": items, "lines": list(lines)}))


def result(the_plan, monitors=()):
    facts = {"nodes": [], "cronjobs": [], "deployments": [
        {"name": "grafana", "namespace": "monitoring", "want": 1, "ready": 1, "settled": True, "answers": None}]}
    return build(source(facts), source({}), source(list(monitors)), NOW, the_plan)


GW = {"id": "pi-gw", "name": "pi-gw", "area": "home", "check": "pi-gw SSH"}
VPN = {"id": "vpn", "name": "VPN gateway", "area": "ephemeral", "built": False, "week": 7}
AKS = {"id": "aks", "name": "AKS", "area": "ephemeral"}


class PlanState(unittest.TestCase):
    def test_planned_shows_the_week_in_every_area(self):
        self.assertEqual(plan_state(False, 7, "ephemeral"), ("planned", "Week 7"))
        self.assertEqual(plan_state(False, 8, "home"), ("planned", "Week 8"))

    def test_built_azure_is_not_connected_yet(self):
        for area in ("core", "ephemeral"):
            self.assertEqual(plan_state(True, None, area), ("not-connected", "not connected yet"))

    def test_the_rest_is_not_checked(self):
        self.assertEqual(plan_state(True, None, "outside"), ("listed", "not checked"))


class RealFile(unittest.TestCase):
    def test_map_yaml_is_valid(self):
        check_plan(yaml.safe_load(MAP_FILE.read_text(encoding="utf-8")))


class CheckPlan(unittest.TestCase):
    def assert_refused(self, reason, items, lines=()):
        with self.assertRaisesRegex(ValueError, reason):
            check_plan({"items": items, "lines": list(lines)})

    def test_mistakes_are_named(self):
        self.assert_refused("twice", [AKS, AKS])
        self.assert_refused("area 'azure'", [{**AKS, "area": "azure"}])
        self.assert_refused("need a week", [{**AKS, "built": False}])
        self.assert_refused("'askk'", [AKS], [{"from": "askk", "to": "aks"}])
        self.assert_refused("name", [{"id": "aks"}])
        with self.assertRaises(ValueError):
            check_plan(None)  # an empty file


class Build(unittest.TestCase):
    def test_a_kuma_check_decides_the_state(self):
        def state(monitors):
            return next(i for i in result(plan([GW]), monitors)["items"] if i["id"] == "pi-gw")["state"]
        self.assertEqual(state([{"id": 1, "name": "pi-gw SSH", "status": 1}]), "up")
        self.assertEqual(state([{"id": 1, "name": "pi-gw SSH", "status": 0}]), "down")
        self.assertEqual(state([]), "unknown")

    def test_a_broken_gateway_is_one_problem_not_two(self):
        r = result(plan([GW]), [{"id": 1, "name": "pi-gw SSH", "status": 0}])
        self.assertEqual(r["problems"], ["monitor/1"])

    def test_items_from_the_map_are_never_problems(self):
        r = result(plan([VPN, AKS]))
        self.assertEqual((r["status"], r["problems"]), ("up", []))

    def test_lines(self):
        lines = [{"from": "pi-gw", "to": "vpn"}, {"from": "deployment/monitoring/grafana", "to": "aks"},
                 {"from": "deployment/monitoring/gone", "to": "aks"}, {"from": "aks", "to": "core"}]
        r = result(plan([GW, VPN, AKS], lines))
        self.assertEqual([n["state"] for n in r["lines"]], ["planned", "built", "missing", "built"])

    def test_a_broken_map_file_is_a_silent_source(self):
        r = result(source(None, ok=False))
        self.assertEqual((r["status"], len(r["items"]), r["lines"]), ("unknown", 1, []))


if __name__ == "__main__":
    unittest.main()
```

**Paste.** Replace the whole file. It now checks that every page file has a route, and it looks at all scripts instead of one.

**`lab-api/tests/test_map_page.py`**

```python
"""The page files and the "last seen" text. No cluster and no browser needed."""

import re
import unittest
from types import SimpleNamespace

from app import overview
from app.overview_core import age_text


class AgeText(unittest.TestCase):
    def test_never(self):
        self.assertEqual(age_text(None), "Unknown")

    def test_seconds(self):
        self.assertEqual(age_text(0), "0 sec ago")
        self.assertEqual(age_text(59), "59 sec ago")

    def test_minutes(self):
        self.assertEqual(age_text(60), "1 min ago")
        self.assertEqual(age_text(3599), "59 min ago")

    def test_hours(self):
        self.assertEqual(age_text(3600), "1 h ago")
        self.assertEqual(age_text(86399), "23 h ago")

    def test_days(self):
        self.assertEqual(age_text(86400), "1 d ago")
        self.assertEqual(age_text(700000), "8 d ago")


class Page(unittest.TestCase):
    def get(self, path):
        return overview.page(SimpleNamespace(url=SimpleNamespace(path=path)))

    def test_every_page_file_is_in_the_image(self):
        for path, name in overview.PAGE_FILES.items():
            self.assertTrue((overview.PAGE_DIR / name).is_file(), name)
            self.assertEqual(self.get(path).headers["cache-control"], "no-cache")

    def test_html_only_links_to_files_we_serve(self):
        html = (overview.PAGE_DIR / overview.PAGE_FILES["/"]).read_text(encoding="utf-8")
        for link in re.findall(r'(?:href|src)="([^"]+)"', html):
            if not link.startswith("#"):  # #map and #list are places on this page
                self.assertIn(link, overview.PAGE_FILES)

    def test_every_page_file_has_a_route(self):
        routes = {getattr(route, "path", None) for route in overview.app.routes}
        self.assertLessEqual(set(overview.PAGE_FILES), routes)

    def test_page_only_reads_and_never_builds_html_from_data(self):
        for file in overview.PAGE_DIR.glob("*.js"):
            script = file.read_text(encoding="utf-8")
            for word in ("innerHTML", "insertAdjacentHTML", "POST"):
                self.assertNotIn(word, script, file.name)


if __name__ == "__main__":
    unittest.main()
```

```powershell
python -m unittest discover -s tests -t .
```

**Expect:** `SyntaxError` or `NameError` while a blank is left, then `Ran 81 tests ... OK`.

## 1.7 The list shows them

Four small edits.

**`lab-api/app/map_page/map_page.html`**: add these four lines directly above the line with `Data sources`.

```html
  <details><summary>Home, outside the cluster <span id="outside-cluster-count"></span></summary><ul id="outside-cluster"></ul></details>
  <details><summary>Azure core <span id="core-count"></span></summary><ul id="core"></ul></details>
  <details><summary>Azure ephemeral <span id="ephemeral-count"></span></summary><ul id="ephemeral"></ul></details>
  <details><summary>Outside services <span id="outside-count"></span></summary><ul id="outside"></ul></details>
```

**`lab-api/app/map_page/map_page.js`**: add this directly above `function fill(`.

```javascript
const WORDS = { "not-connected": "not connected yet", listed: "not checked" };

```

In the last line of `fill`, change `${n} ${state}` to `${n} ${WORDS[state] || state}`. The line should read:

```javascript
  $(`${id}-count`).textContent = Object.entries(count).map(([state, n]) => `${n} ${WORDS[state] || state}`).join(", ");
```

In the same file, in `draw`, add this directly below `fill("checks", data.monitors, checkRow);`

```javascript
  const area = (a) => data.items.filter((i) => i.area === a);
  fill("outside-cluster", kind("device"), itemRow);
  fill("core", area("core"), itemRow);
  fill("ephemeral", area("ephemeral"), itemRow);
  fill("outside", area("outside"), itemRow);
```

**`lab-api/app/map_page/map_page.css`**: add this at the very end. If the last line has no line break after it, press Enter first.

```css

/* Things from map.yaml that nothing checks yet */
.planned, .not-connected { border-color: var(--muted); border-left-style: dashed; }
.planned .detail, .not-connected .detail, .listed .detail { color: var(--muted); }
#headline { border: 0; }
```

## 1.8 Look at it

```powershell
python preview.py
```

Open `http://localhost:8000`. The command keeps running, and Ctrl+C stops it.

**Predict before you open the groups:** how many Azure items are planned, and what does AKS say?

**Expect:**

- "Everything is up". Planned and unconnected things are not problems.
- `Azure core 5 not connected yet`, `Azure ephemeral 4 not connected yet, 5 planned` and `Outside services 5 not checked`.
- `Home, outside the cluster 1 up, 1 planned`. pi-gw is up because the made-up Kuma says so.
- `map.yaml` is a fourth data source.

Stop the preview, then commit:

```powershell
cd ..
git add docs/live-map/build-3-isometric-map.md
git add k8s/map/map.yaml
git add lab-api/preview.py
git add lab-api/requirements.in
git add lab-api/app/overview_core.py
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.js
git add lab-api/app/map_page/map_page.css
git add lab-api/tests/test_map_yaml.py
git add lab-api/tests/test_map_page.py
git status --short
git commit -m "Live map part 3: map.yaml in the API and the list"
cd lab-api
```

**Session 1 done:** the list shows the whole lab, including what does not exist yet.

---

# Session 2: the blocks

## 2.1 How flat pictures look 3D

There is no 3D library. Two small functions do the work:

- `cellOf` gives every item a cell in a grid: column and row.
- `toScreen` turns a spot on the ground into pixels. One step along `x` goes 40 pixels right and 20 down. One step along `y` goes 40 left and 20 down. Height only moves things up.

A block is then three flat faces in three shades of one color. Blocks at the back are drawn first, so the ones in front cover them.

## 2.2 The page gets two views

**Paste.** Replace the whole file. The list is the same, now inside `list-view`.

**`lab-api/app/map_page/map_page.html`**

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#13122b">
  <title>Wake Lab</title>
  <link rel="stylesheet" href="/map_page.css">
  <link rel="stylesheet" href="/map_iso.css">
  <script src="/map_iso.js" defer></script>
  <script src="/map_page.js" defer></script>
</head>
<body>
  <header>
    <h1>Wake Lab</h1>
    <p id="headline" role="status">Loading</p>
    <p id="updated"></p>
    <nav aria-label="View"><a id="map-link" href="#map">Map</a><a id="list-link" href="#list">List</a></nav>
  </header>

  <section id="problems-box" hidden>
    <h2>Problems</h2>
    <ul id="problems"></ul>
  </section>

  <!-- map_iso.js and map_lines.js draw in here. -->
  <section id="map-view" aria-label="Map" hidden>
    <div id="map-scroll"></div>
    <p id="map-missing"></p>
    <div id="legend">
      <span class="key key-up">up</span><span class="key key-warn">warning</span><span class="key key-down">down</span>
      <span class="key key-maintenance">maintenance</span><span class="key key-not-connected">not connected yet</span>
      <span class="key key-planned">planned</span><span class="key key-off">off</span>
      <span>Lines show how things are wired, not live traffic.</span>
    </div>
    <div id="selected" aria-live="polite"><p>Click a block to see more.</p></div>
  </section>

  <!-- One block per group. map_page.js fills each list and its count, and never touches open/closed. -->
  <div id="list-view">
    <details open><summary>Nodes <span id="nodes-count"></span></summary><ul id="nodes"></ul></details>
    <details><summary>Apps <span id="apps-count"></span></summary><ul id="apps"></ul></details>
    <details><summary>Jobs <span id="jobs-count"></span></summary><ul id="jobs"></ul></details>
    <details><summary>Kuma checks <span id="checks-count"></span></summary><ul id="checks"></ul></details>
    <details><summary>Home, outside the cluster <span id="outside-cluster-count"></span></summary><ul id="outside-cluster"></ul></details>
    <details><summary>Azure core <span id="core-count"></span></summary><ul id="core"></ul></details>
    <details><summary>Azure ephemeral <span id="ephemeral-count"></span></summary><ul id="ephemeral"></ul></details>
    <details><summary>Outside services <span id="outside-count"></span></summary><ul id="outside"></ul></details>
    <details open><summary>Data sources <span id="sources-count"></span></summary><ul id="sources"></ul></details>
  </div>
</body>
</html>
```

**`lab-api/app/overview.py`**: near the end, replace the line `    "map_page.css", "map_page.js")}` with:

```python
    "map_page.css", "map_page.js", "map_iso.css", "map_iso.js")}
```

**`lab-api/app/map_page/map_page.js`**: in `draw`, add this as the last line, directly below `fill("sources", ...)`.

```javascript
  try { drawMap(data); } catch (error) { console.error(error); } // a bug in the map must not break the list
```

## 2.3 The drawing

### You write 2: `cellOf`

**Paste**, then fill in the two blanks in `cellOf`. Items are numbered 0, 1, 2 and so on. With 6 columns, items 0 to 5 fill the first row and item 6 starts the second.

| Item number | Columns | Column | Row |
|---|---|---|---|
| 0 | 6 | 0 | 0 |
| 5 | 6 | 5 | 0 |
| 6 | 6 | 0 | 1 |
| 14 | 6 | ? | ? |

- Blank 1: which operator gives the remainder of a division? It is the same one in Python.
- Blank 2: which operator divides? JavaScript has no `//`. That is why `Math.floor` is around it: it drops the part after the decimal point.

**`lab-api/app/map_page/map_iso.js`**

```javascript
"use strict";
// Draws the same data as the list, as blocks on four areas. map_page.js calls drawMap(data).
// Three steps: give every item a cell, turn cells into pixels, draw from back to front.

const UNIT = 40;       // pixels for one step along the ground
const CELL = 2.3;      // steps from one block to the next
const HEADROOM = 90;   // free pixels above an area, for tall blocks and their names
const NAME_LIFT = 30;  // how far a name floats above its block
const GAP = 1.6;       // steps between home and the outside services
const SVG = "http://www.w3.org/2000/svg";

// Columns are fixed and rows grow, so a new block never changes the width of an area.
const MAP_AREAS = {
  home: { title: "Home lab", note: "K3s on Raspberry Pi, and pi-gw", columns: 6 },
  outside: { title: "Outside services", note: "Reached over the internet", columns: 5 },
  core: { title: "Azure core", note: "Always on, from lab-core", columns: 3 },
  ephemeral: { title: "Azure ephemeral", note: "Destroyed every night, from lab-ephemeral", columns: 4 },
};
const HOME_ORDER = ["node", "device", "deployment", "cronjob"];

// Each shape is a list of boxes: [x, y, width, depth, bottom, height]. x and y count from the middle.
const SHAPES = {
  rack: [[0, 0, 1.2, 1.2, 0, 16], [0, 0, 1.2, 1.2, 18, 16], [0, 0, 1.2, 1.2, 36, 16]],
  box: [[0, 0, 1.2, 1.2, 0, 26]],
  tile: [[0, 0, 1.2, 1.2, 0, 12]],
  router: [[0, 0, 1.5, 1.0, 0, 12], [-0.5, -0.3, 0.1, 0.1, 12, 18], [0.5, -0.3, 0.1, 0.1, 12, 18]],
  stack: [[0, 0, 1.3, 1.3, 0, 7], [0, 0, 1.2, 1.2, 10, 7], [0, 0, 1.1, 1.1, 20, 7]],
  cubes: [[-0.35, -0.35, 0.55, 0.55, 0, 22], [0.35, -0.35, 0.55, 0.55, 0, 22], [-0.35, 0.35, 0.55, 0.55, 0, 22], [0.35, 0.35, 0.55, 0.55, 0, 22]],
  pair: [[-0.42, 0, 0.6, 1.3, 0, 12], [0.42, 0, 0.6, 1.3, 0, 12]],
};
const KIND_SHAPE = { node: "rack", cronjob: "tile" };

let mapData = null;
let selectedId = null;

function svgPart(name, attributes, text) {
  const part = document.createElementNS(SVG, name);
  for (const [key, value] of Object.entries(attributes)) part.setAttribute(key, value);
  if (text) part.textContent = text;
  return part;
}

// Item number index (0, 1, 2 ...) gets the next free cell: left to right, then the next row.
function cellOf(index, columns) {
  return { column: index ____ columns, row: Math.floor(index ____ columns) };
}

// The isometric trick: x runs down to the right, y down to the left, z straight up.
function toScreen(origin, x, y, z = 0) {
  return [origin.x + (x - y) * UNIT, origin.y + ((x + y) * UNIT) / 2 - z];
}

const pathOf = (points) => `M${points.map((p) => p.map((n) => n.toFixed(1)).join(" ")).join("L")}Z`;

// Three faces are enough: the other three point away from you.
function drawBox(parent, origin, x, y, width, depth, bottom, height) {
  const at = (px, py, z) => toScreen(origin, px, py, z);
  const [x2, y2, top] = [x + width, y + depth, bottom + height];
  parent.append(
    svgPart("path", { class: "face-left", d: pathOf([at(x, y2, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x, y2, top)]) }),
    svgPart("path", { class: "face-right", d: pathOf([at(x2, y, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x2, y, top)]) }),
    svgPart("path", { class: "face-top", d: pathOf([at(x, y, top), at(x2, y, top), at(x2, y2, top), at(x, y2, top)]) }),
  );
}

// Every area makes room for the blocks it has today, then gets a place on the page.
function layOut(items) {
  const slabs = {};
  for (const [name, area] of Object.entries(MAP_AREAS)) {
    const own = items.filter((i) => i.area === name);
    if (name === "home") own.sort((a, b) => HOME_ORDER.indexOf(a.kind) - HOME_ORDER.indexOf(b.kind));
    const rows = Math.max(1, Math.ceil(own.length / area.columns));
    slabs[name] = { ...area, name, items: own, w: area.columns * CELL + 0.4, d: rows * CELL + 0.4 };
  }
  const { home, outside, core, ephemeral } = slabs;
  const sizeOf = (slab) => (slab.w + slab.d) * UNIT; // width on screen. The height is half of it

  // Left: home, with the outside services lying in front of it.
  const deep = home.d + GAP + outside.d;
  home.origin = { x: deep * UNIT, y: HEADROOM };
  const [ox, oy] = toScreen(home.origin, 0, home.d + GAP);
  outside.origin = { x: ox, y: oy };
  const leftWidth = home.origin.x + Math.max(home.w, outside.w - home.d - GAP) * UNIT;

  // Right: Azure core above Azure ephemeral.
  core.origin = { x: leftWidth + 30 + core.d * UNIT, y: HEADROOM };
  const below = HEADROOM + sizeOf(core) / 2 + HEADROOM;
  ephemeral.origin = { x: leftWidth + 30 + ephemeral.d * UNIT, y: below };

  const places = {}; // item id -> the middle of its block, on the ground
  for (const slab of Object.values(slabs)) {
    slab.left = slab.origin.x - slab.d * UNIT;
    slab.foot = slab.origin.y + sizeOf(slab) / 2;
    slab.items.forEach((item, index) => {
      const cell = cellOf(index, slab.columns);
      const [x, y] = [0.2 + (cell.column + 0.5) * CELL, 0.2 + (cell.row + 0.5) * CELL];
      places[item.id] = { item, origin: slab.origin, x, y };
    });
  }
  return {
    slabs, places,
    width: leftWidth + 30 + Math.max(sizeOf(core), sizeOf(ephemeral)),
    height: Math.max(...Object.values(slabs).map((slab) => slab.foot)) + 24,
  };
}

function shapeOf(item) {
  return SHAPES[item.shape] || SHAPES[KIND_SHAPE[item.kind]] || SHAPES.box;
}

function heightOf(item) {
  return Math.max(...shapeOf(item).map((box) => box[4] + box[5]));
}

// The second line under a name. Healthy things stay quiet, everything else says why.
function shortNote(item) {
  if (item.state === "unknown") return "unknown";
  if (item.state !== "up") return item.detail;
  const r = item.readings;
  return r && r.state === "ok" && r.temp_c !== null ? `${Math.round(r.temp_c)} °C` : "";
}

const shorten = (name) => (name.length > 20 ? `${name.slice(0, 19)}…` : name);

function drawSlab(svg, slab) {
  const group = svgPart("g", { class: `slab ${slab.name}` });
  drawBox(group, slab.origin, 0, 0, slab.w, slab.d, -10, 10);
  // The corner to the lower left of an area is empty. For home it is not, so its title goes on top.
  const y = slab.name === "home" ? 30 : slab.foot - 14;
  const x = slab.name === "home" ? 0 : slab.left;
  group.append(
    svgPart("text", { class: "slab-title", x, y }, slab.title),
    svgPart("text", { class: "slab-note", x, y: y + 20 }, slab.note),
  );
  svg.append(group);
}

function drawBlock(svg, place) {
  const { item, origin, x, y } = place;
  const group = svgPart("g", {
    class: `block ${item.area} ${item.state}${item.id === selectedId ? " selected" : ""}`,
    "data-id": item.id, role: "button", tabindex: "0", "aria-pressed": item.id === selectedId, "aria-label": `${item.name}, ${item.detail}`,
  });
  group.append(svgPart("title", {}, `${item.name}: ${item.detail}`));
  group.append(svgPart("path", { class: "pad", d: pathOf([[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([dx, dy]) => toScreen(origin, x + dx, y + dy))) }));
  for (const [dx, dy, w, d, bottom, height] of shapeOf(item)) {
    drawBox(group, origin, x + dx - w / 2, y + dy - d / 2, w, d, bottom, height);
  }
  group.addEventListener("click", () => selectBlock(item.id));
  group.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    selectBlock(item.id);
  });
  svg.append(group);
}

// Names go on last, so no block can cover them.
function drawName(svg, place) {
  const { item, origin, x, y } = place;
  const note = shortNote(item);
  const [cx, cy] = toScreen(origin, x, y, heightOf(item) + NAME_LIFT);
  const group = svgPart("g", { class: `name-tag ${item.state}` });
  group.append(svgPart("text", { x: cx, y: note ? cy - 15 : cy }, shorten(item.name)));
  if (note) group.append(svgPart("text", { class: "note", x: cx, y: cy }, note));
  svg.append(group);
}

function selectBlock(id) {
  selectedId = id === selectedId ? null : id;
  drawMap(mapData);
}

function showSelected(data) {
  const item = data.items.find((i) => i.id === selectedId);
  const box = $("selected");
  const title = document.createElement("h2");
  const text = document.createElement("p");
  if (!item) {
    text.textContent = "Click a block to see more.";
    box.className = "nothing";
    box.replaceChildren(text);
    return;
  }
  const nameOf = (id) => (MAP_AREAS[id] ? MAP_AREAS[id].title : (data.items.find((i) => i.id === id) || { name: id }).name);
  const facts = [item.detail];
  if (item.namespace) facts.push(`namespace ${item.namespace}`);
  if (item.kind === "node") facts.push(nodeNote(item));
  if (item.kind === "cronjob") facts.push(`last success ${item.last_success_ago}`);
  for (const line of data.lines) {
    if (line.from === item.id) facts.push(`${line.label} → ${nameOf(line.to)}`);
    if (line.to === item.id) facts.push(`${line.label} ← ${nameOf(line.from)}`);
  }
  title.textContent = item.name;
  text.textContent = facts.join("  ·  ");
  box.className = item.state;
  box.replaceChildren(title, text);
}

function drawMap(data) {
  mapData = data;
  const focused = document.activeElement && document.activeElement.getAttribute("data-id");
  const map = layOut(data.items);
  const svg = svgPart("svg", { viewBox: `-10 0 ${map.width + 20} ${map.height}`, role: "group", "aria-label": "Lab map" });
  for (const slab of Object.values(map.slabs)) drawSlab(svg, slab);
  // Back to front: a block further down the screen is nearer to you.
  const places = Object.values(map.places).sort((a, b) => a.x + a.y - (b.x + b.y));
  for (const place of places) drawBlock(svg, place);
  for (const place of places) drawName(svg, place);
  $("map-scroll").replaceChildren(svg);
  showSelected(data);
  if (focused) {
    const again = [...svg.querySelectorAll("[data-id]")].find((b) => b.getAttribute("data-id") === focused);
    if (again) again.focus({ preventScroll: true });
  }
}

// Map or list: the address decides, so both can be bookmarked. A narrow screen starts with the list.
function showView() {
  const wide = window.matchMedia("(min-width: 800px)").matches;
  const view = location.hash === "#list" || location.hash === "#map" ? location.hash.slice(1) : wide ? "map" : "list";
  for (const name of ["map", "list"]) {
    $(`${name}-view`).hidden = view !== name;
    $(`${name}-link`).setAttribute("aria-current", view === name ? "page" : "false");
  }
  document.body.classList.toggle("wide", view === "map");
}

window.addEventListener("hashchange", showView);
document.addEventListener("DOMContentLoaded", showView);
```

- In home, nodes come first, then pi-gw and Postgres, then apps and jobs. Which row and column does number 14 get?
- Why are columns fixed while rows grow?
- `drawName` runs in a loop of its own, after all blocks. What would happen in one loop?

**Paste.** New file.

**`lab-api/app/map_page/map_iso.css`**

```css
/* The map view. Colors are Midnight, from docs/live-map/design.md. */
:root {
  --ground: #181634;
  --rule: #4d4987;
  --quiet: #908cc0;
  --line: #a9a4e0;
}

body.wide { max-width: 1680px; }
[hidden] { display: none !important; }

/* Title on the left, the Map and List switch on the right. */
header { position: relative; }
nav { position: absolute; top: 0; right: 0; display: flex; gap: 8px; }
nav a { padding: 8px 18px; border: 1px solid var(--rule); border-radius: 8px; color: var(--text); text-decoration: none; }
nav a[aria-current="page"] { background: var(--home); color: #1c1147; font-weight: 600; }

#map-scroll { overflow-x: auto; }
#map-scroll svg { display: block; width: 100%; min-width: 1100px; height: auto; }
#map-missing { color: var(--warn); }

/* Areas: top, left and right face */
.slab.home { --top: #292452; --left: #1e1a3e; --title: #c9b7ff; }
.slab.core { --top: #14394a; --left: #0f2a37; --title: #74e0f2; }
.slab.ephemeral { --top: #1b2a57; --left: #152044; --title: #8db6ff; }
.slab.outside { --top: #2f2743; --left: #231d33; --title: #eed3e4; }
.slab { --right: var(--left); }
.slab.ephemeral path { stroke: #3d6fd6; stroke-dasharray: 7 6; }

/* Blocks. The state rules come later, so they win over the area color. */
.block.home { --top: #c0aaff; --left: #8266d9; --right: #5d45ab; }
.block.core { --top: #74e0f2; --left: #2b9fb8; --right: #1d7287; }
.block.ephemeral { --top: #79a9ff; --left: #3d6fd6; --right: #2a4f9e; }
.block.outside { --top: #eed3e4; --left: #ae8aa2; --right: #7f6176; }
.block.warn { --top: #ffd76a; --left: #d0a02e; --right: #94701b; }
.block.down { --top: #ff8f7a; --left: #d64d38; --right: #983225; }
.face-top { fill: var(--top); }
.face-left { fill: var(--left); }
.face-right { fill: var(--right); }

.block { cursor: pointer; outline: none; }
.block .pad { fill: var(--ground); stroke: var(--rule); }
.block:hover .pad, .block:focus-visible .pad, .block.selected .pad { fill: #444079; stroke: #fff; stroke-width: 2; }
.block.maintenance path:not(.pad) { stroke: var(--maintenance); stroke-width: 2.5; }
.block.unknown path:not(.pad) { opacity: 0.4; }
.block.off path:not(.pad), .block.planned path:not(.pad) { fill: #1a1838; stroke: var(--quiet); stroke-dasharray: 4 4; }
/* Built, but nothing asks Azure yet: the area color as an outline, so it reads as neither up nor off. */
.block.not-connected path:not(.pad) { fill: #16294a; stroke: var(--top); stroke-width: 1.5; }

/* Text gets an outline in the background color, so it stays readable on top of anything. */
#map-scroll text { fill: var(--text); font-size: 14px; font-weight: 600; paint-order: stroke; stroke: var(--bg); stroke-width: 5px; stroke-linejoin: round; }
.name-tag { pointer-events: none; text-anchor: middle; }
#map-scroll .note { fill: var(--muted); font-size: 12.5px; font-weight: 400; }
#map-scroll .name-tag.down .note { fill: var(--down); }
#map-scroll .name-tag.warn .note { fill: var(--warn); }
#map-scroll .name-tag.maintenance .note { fill: var(--maintenance); }
#map-scroll .slab-title { fill: var(--title); font-size: 19px; stroke: none; }
#map-scroll .slab-note { fill: var(--muted); font-weight: 400; stroke: none; }

.line { pointer-events: none; }
.line path { fill: none; stroke: var(--line); stroke-width: 2; }
.line .line-halo { stroke: var(--bg); stroke-width: 5; opacity: 0.6; }
.line.planned .line-path { stroke: var(--quiet); stroke-dasharray: 4 7; }
.line.on .line-path { stroke: #fff; stroke-width: 3.5; }
.arrow-head { fill: var(--line); }
#map-scroll .line text { fill: var(--line); font-size: 12.5px; font-weight: 400; text-anchor: middle; }
#map-scroll .line.on text { fill: #fff; font-weight: 600; }

#legend { display: flex; flex-wrap: wrap; gap: 6px 18px; margin: 8px 0; color: var(--muted); font-size: 14px; }
.key::before { content: ""; display: inline-block; width: 11px; height: 11px; margin-right: 6px; border: 1.5px solid transparent; border-radius: 3px; vertical-align: -2px; }
.key-up::before { background: var(--home); }
.key-warn::before { background: var(--warn); }
.key-down::before { background: var(--down); }
.key-maintenance::before { border-color: var(--maintenance); background: #8266d9; }
.key-not-connected::before { border-color: var(--maintenance); background: #16294a; }
.key-planned::before, .key-off::before { border: 1.5px dashed var(--quiet); }

/* Stays in sight while you scroll the map. */
#selected { position: sticky; bottom: 12px; margin-top: 12px; padding: 12px 16px; border-left: 4px solid var(--home); border-radius: 8px; background: var(--panel); }
#selected.nothing { position: static; color: var(--muted); }
#selected h2 { margin: 0; font-size: 18px; }
#selected.down { border-color: var(--down); }
#selected.warn { border-color: var(--warn); }
#selected.maintenance { border-color: var(--maintenance); }
```

## 2.4 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py
```

**Expect:** 81 tests pass, even with a blank left, because no test runs the JavaScript. In the browser, a blank means you only get the list, and the Map button does nothing. Press F12, and the console says `Unexpected identifier '____'`.

With the blanks filled in:

- Four areas: Home lab, Outside services, Azure core and Azure ephemeral.
- Azure core and part of ephemeral are outlines with "not connected yet". The planned ones are grey and dashed, with a week.
- Click a block and the bar below says more. Tab and Enter work too. Click it again to let go.
- **List** shows the page you had before.

Now some trouble. Stop it with Ctrl+C, and run each of these in turn:

```powershell
python preview.py busy
```

**Predict:** four problems. Which two blocks are red, which two are yellow, and why is pi-node3 not in the list?

```powershell
python preview.py new-app
```

**Predict:** where does the new Deployment `hello-map` land? Nothing in the page knows its name.

**Expect:** it is the first app, right after Postgres, because apps are sorted by namespace and `demo` comes first. The other apps and the jobs move up one cell.

Commit:

```powershell
cd ..
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.js
git add lab-api/app/map_page/map_iso.js
git add lab-api/app/map_page/map_iso.css
git status --short
git commit -m "Live map part 3: blocks on four areas"
cd lab-api
```

**Session 2 done:** the map, and a new app that places itself.

---

# Session 3: the lines

## 3.1 Draw them

**Paste, then explain.** New file.

**`lab-api/app/map_page/map_lines.js`**

```javascript
"use strict";
// The connection lines of the map. They come from map.yaml: { from, to, label, state }.

// Where a line starts or ends: just above a block, or the middle of a whole area.
function endPoint(id, map) {
  const slab = map.slabs[id];
  if (slab) return toScreen(slab.origin, slab.w / 2, slab.d / 2);
  const place = map.places[id];
  return toScreen(place.origin, place.x, place.y, heightOf(place.item) / 2);
}

// The label goes on the first spot along the curve that is not on top of a name or another label.
function labelSpot(curve, text, taken) {
  const half = text.length * 3.6;
  const spots = [0.5, 0.4, 0.6, 0.3, 0.7, 0.22, 0.78, 0.15, 0.85].map((t) => curve(t));
  const isFree = ([x, y]) => taken.every((n) => Math.abs(n.x - x) > n.half + half || Math.abs(n.y - y) > 20);
  const [x, y] = spots.find(isFree) || spots[0];
  taken.push({ x, y, half });
  return { x, y: y + 4 };
}

function drawLine(svg, line, map, taken) {
  const [x1, y1] = endPoint(line.from, map);
  const [x2, y2] = endPoint(line.to, map);
  const length = Math.hypot(x2 - x1, y2 - y1);
  // A curve with one control point: halfway, lifted a little. Longer lines get a higher arc.
  const [cx, cy] = [(x1 + x2) / 2, (y1 + y2) / 2 - Math.min(120, length * 0.25)];
  // Stop short of the target, so the arrowhead is not hidden inside the block.
  const back = Math.hypot(x2 - cx, y2 - cy);
  const gap = Math.min(30, back / 2);
  const [ex, ey] = [x2 - ((x2 - cx) / back) * gap, y2 - ((y2 - cy) / back) * gap];

  const on = line.from === selectedId || line.to === selectedId;
  const group = svgPart("g", { class: `line ${line.state}${on ? " on" : ""}` });
  const path = `M${x1} ${y1}Q${cx} ${cy} ${ex} ${ey}`;
  const curve = (t) => [(1 - t) ** 2 * x1 + 2 * t * (1 - t) * cx + t ** 2 * ex, (1 - t) ** 2 * y1 + 2 * t * (1 - t) * cy + t ** 2 * ey];
  group.append(
    svgPart("path", { class: "line-halo", d: path }),
    svgPart("path", { class: "line-path", d: path, "marker-end": "url(#arrow)" }),
    svgPart("text", labelSpot(curve, line.label, taken), line.label),
  );
  svg.append(group);
}

function drawLines(svg, lines, map) {
  const marker = svgPart("marker", { id: "arrow", viewBox: "0 0 10 10", refX: 8, refY: 5, markerWidth: 6, markerHeight: 6, orient: "auto" });
  marker.append(svgPart("path", { d: "M0 0L10 5L0 10Z", class: "arrow-head" }));
  svg.append(marker);
  const found = lines.filter((line) => line.state !== "missing");
  const taken = Object.values(map.places).map(({ item, origin, x, y }) => {
    const [cx, cy] = toScreen(origin, x, y, heightOf(item) + NAME_LIFT + 8);
    return { x: cx, y: cy, half: Math.max(shorten(item.name).length, shortNote(item).length) * 3.8 };
  });
  for (const line of found) drawLine(svg, line, map, taken);
  const missing = lines.filter((line) => line.state === "missing").map((line) => `${line.from} → ${line.to}`);
  $("map-missing").textContent = missing.length ? `Not drawn, because one end was not found: ${missing.join(", ")}` : "";
}
```

- What does the page do with a line when one of its ends no longer exists?

## 3.2 Hook it up

Three one-line edits.

**`lab-api/app/map_page/map_page.html`**: add this directly below the `map_iso.js` line.

```html
  <script src="/map_lines.js" defer></script>
```

**`lab-api/app/overview.py`**: replace the line with the four file names with:

```python
    "map_page.css", "map_page.js", "map_iso.css", "map_iso.js", "map_lines.js")}
```

**`lab-api/app/map_page/map_iso.js`**: in `drawMap`, add this directly **above** the line `for (const place of places) drawName(svg, place);`

```javascript
  drawLines(svg, data.lines, map);
```

## 3.3 You write 3: three lines

**`k8s/map/map.yaml`**: replace the last line, `lines: []`, with this block. Then replace each `____` with a whole line in the same shape.

```yaml
lines:
  - { from: deployment/kuma/uptime-kuma, to: discord, label: alerts }
  - ____   # 1
  - { from: cronjob/triage/triage, to: foundry, label: evidence }
  - { from: foundry, to: discord, label: likely cause }
  - ____   # 2
  - { from: github, to: core, label: Terraform }
  - { from: github, to: ephemeral, label: Terraform }
  - ____   # 3
```

| Blank | From | To | Label |
|---|---|---|---|
| 1 | Prometheus | Grafana | `metrics` |
| 2 | The cluster heartbeat | Healthchecks.io | `heartbeat` |
| 3 | pi-gw | VPN gateway | `VPN` |

- For things from `map.yaml`, use the `id`.
- For things the map finds, use the kind, namespace and name. Look them up in the list page: open Apps and Jobs. The heartbeat is a CronJob.
- You don't write "planned" anywhere. The VPN gateway already says `built: false`.

## 3.4 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py
```

**Expect:** the tests fail while a `____` is left (`string indices must be integers`: a line has to be a `{ from, to, label }` block). Then:

- Eight solid or dashed lines with labels. Only the one from pi-gw to the VPN gateway is dashed.
- Click Discord: its two lines turn white, and the bar says `alerts ← uptime-kuma` and `likely cause ← Foundry`.
- No yellow text saying "Not drawn".

## 3.5 Break it on purpose

Leave the preview running. It reads `map.yaml` again by itself, so give each change up to 45 seconds.

**A. An id that doesn't exist.** In the line from Kuma, change `to: discord` to `to: discrod` and save.

**Predict:** does the map go empty?

**Expect:** no. The map keeps the last good file, and the headline says "No known problems, but a data source is silent". The terminal gives the reason: `map.yaml: a line points at 'discrod', which is not an id`. The unit tests fail too, so a pull request with this typo turns red.

Change it back and wait for "Everything is up".

**B. A Deployment that isn't there.** In your first line, change `grafana` to `grafanna` and save.

**Predict:** will the tests catch this one?

**Expect:** no, because only the cluster knows which Deployments exist. The map does say it, in yellow: `Not drawn, because one end was not found`. This is also what you see if you rename an app later.

Change it back, run the tests once more, and commit:

```powershell
cd ..
git add k8s/map/map.yaml
git add lab-api/app/overview.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_iso.js
git add lab-api/app/map_page/map_lines.js
git status --short
git commit -m "Live map part 3: connection lines"
```

**Session 3 done:** the finished map, with made-up data.

---

# Session 4: ship it

These commands run from the repo root.

## 4.1 Is 0.1.10 really free?

In git, 0.1.10 only appears as a plan in `docs/week-06.md`, and it was never the version on `main`. I could not reach the registry itself, so check that on node2:

```bash
IMG=wakethelight/lab-api
TOKEN=$(curl -s "https://ghcr.io/token?scope=repository:$IMG:pull" | grep -o '"token":"[^"]*"' | cut -d'"' -f4)
curl -s -H "Authorization: Bearer $TOKEN" "https://ghcr.io/v2/$IMG/tags/list?n=1000" | tr ',' '\n' | grep '"0\.'
```

That token is anonymous and only reads public images.

**Expect:** 0.1.9 is the highest. **If 0.1.10 is there**, or you did Week 6 Session 3 first, use the next free number everywhere below and skip 4.2.

## 4.2 The version, and Week 6 moves up one (PC)

**`k8s/lab-api-image/kustomization.yaml`**: change the last line.

```yaml
    newTag: "0.1.10"
```

`docs/week-06.md` planned 0.1.10 and 0.1.11. They become 0.1.11 and 0.1.12. Run this **once**:

```powershell
$path = Join-Path (Get-Location) "docs\week-06.md"
$text = [IO.File]::ReadAllText($path)
$text = $text.Replace("0.1.11", "0.1.12").Replace("0.1.10", "0.1.11")
$text = $text.Replace("0.1.9 before you start", "0.1.10 before you start").Replace("same as 0.1.9", "same as 0.1.10")
[IO.File]::WriteAllText($path, $text)
git diff --stat docs/week-06.md
git grep -n "0\.1\.1[0-2]" -- docs/week-06.md
```

**Expect:** 10 lines changed. In the list, 0.1.10 shows up twice, both times as the version you already have.

## 4.3 Give the pod the file

**Paste.** Replace the whole file.

**`k8s/map/kustomization.yaml`**

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - map-rbac.yaml
  - map-api.yaml
  - ingress-ts.yaml
components:
  - ../lab-api-image
# The name gets a hash of the content, so an edit to map.yaml also restarts the pod.
configMapGenerator:
  - name: map-file
    namespace: map
    files:
      - map.yaml
```

**`k8s/map/map-api.yaml`**: two edits.

1. Directly below `value: lab,apps,gw`, add:

```yaml
            - name: MAP_FILE
              value: /etc/live-map/map.yaml
          volumeMounts:
            - name: map-file
              mountPath: /etc/live-map
              readOnly: true
```

2. Directly below the last `periodSeconds: 20`, above the `---`, add:

```yaml
      volumes:
        - name: map-file
          configMap:
            name: map-file   # made from map.yaml by kustomization.yaml
```

`volumes` lines up with `containers`, and `volumeMounts` lines up with `env`.

- **Think first:** the ConfigMap is called `map-file` here. What will it be called in the cluster, and why is that useful?

```powershell
python scripts\check_lab_api_version.py origin/main
kubectl kustomize k8s/map | Select-String "map-file|lab-api:"
git grep -n --untracked "____" -- k8s lab-api
```

**Expect:** `OK, everything that follows lab-api is on 0.1.10`. Then `map-file-` with a hash in two places, the image on 0.1.10, and nothing from the last command. The plain `map-file` lines are the volume's own name inside the pod.

## 4.4 Pull request

```powershell
git add k8s/lab-api-image/kustomization.yaml
git add k8s/map/kustomization.yaml
git add k8s/map/map-api.yaml
git add docs/week-06.md
git status --short
git commit -m "Live map part 3: the isometric map (lab-api 0.1.10)"
git push -u origin lab/map-iso
gh pr create --fill
gh pr checks --watch
```

**Predict:** `versions` and `test` are green, and `image` is skipped. Then:

```powershell
gh pr merge --squash --delete-branch
gh run watch
```

Pick the `lab-api` run on `main`, and **wait for `image` to go green.** It says "not found" for 0.1.10 first, which is what makes it build.

## 4.5 Deploy (node2)

```bash
cd ~/homelab-wake1 && git pull   # or wherever your clone is
for app in pulse ops map triage; do bash k8s/$app/apply.sh --release || break; done
kubectl -n map get configmap
```

**Expect:** four times `releasing ...0.1.9 -> ...0.1.10`, and a ConfigMap named `map-file-` with a hash. `map-api` waits for its new pod before the loop goes on.

## 4.6 Open it

`https://maps.tail1e129f.ts.net`

**Predict:** which blocks will look different from the preview?

**Expect:**

- Your real nodes with real temperatures, and your real apps and jobs.
- pi-gw is up. If it says "unknown", click it. `Kuma has no 'pi-gw SSH'` means that monitor has another name, or is not on the `lab`, `apps` or `gw` status page. Fix the name after `check:` in `map.yaml`.
- Every built Azure block says "not connected yet".
- No "Not drawn" text. If there is, the text names the end it could not find.

## 4.7 A new Deployment places itself (node2)

The done-when for J10. This uses an image your nodes already have:

```bash
kubectl create namespace demo
kubectl -n demo create deployment hello-map --image=ghcr.io/wakethelight/lab-api:0.1.2
```

**Expect:** within a minute, `hello-map` is on the map and in the list. It may be red for a moment while the pod starts.

Then switch it off, and remove it:

```bash
kubectl -n demo scale deployment hello-map --replicas=0
```

**Predict:** red, or grey? **Expect:** a grey dashed outline, "scaled to 0". Off on purpose is not a problem.

```bash
kubectl delete namespace demo
```

**Expect:** the block is gone within a minute.

## Changing the map later

A new line or planned item needs no release. Edit `k8s/map/map.yaml`, merge, then on node2:

```bash
git pull
bash k8s/map/apply.sh
```

- When you build a planned item, set `built: true` in the same pull request and remove its `week`. Its lines turn solid by themselves.
- After Week 6 Session 6 there is a Deployment `triage-hook`. A line from `deployment/kuma/uptime-kuma` to `deployment/triage/triage-hook` completes the alert path.
- When Postgres is live and has its own block, delete its line from `map.yaml`.

## If something goes wrong

| You see | Likely cause | Do this |
|---|---|---|
| `Activate.ps1 cannot be loaded` | PowerShell blocks scripts | `Set-ExecutionPolicy -Scope Process RemoteSigned`, for this window only. Then activate again |
| `ModuleNotFoundError: fastapi` | The virtual environment is not active | Run the `Activate.ps1` line from 1.1 |
| The preview says the port or address is in use | An older preview is still running | Ctrl+C in that window |
| Only the list shows, or the map is empty | An error in one of the map scripts | F12, Console. Look for `____` first |
| Your CSS or JavaScript edit doesn't show | The page is still the old one | Reload the browser. After a Python edit, restart the preview |
| "a data source is silent", and Azure and outside are empty | The pod can't read `map.yaml` | `kubectl -n map logs deploy/map-api --tail=20` gives the reason |
| Pod stuck in `ContainerCreating` | The ConfigMap is missing, because someone ran `kubectl apply -f` | `bash k8s/map/apply.sh` |
| `ImagePullBackOff` | The image was not built yet | Wait for the `image` job. The old pod keeps serving |

**Rolling back:** set `newTag` to `0.1.9`, merge, then `apply.sh --release`. The old version ignores `map.yaml`. The next release after that is 0.1.11, never 0.1.10 again.

## Done when

- [ ] A new Deployment appeared without editing the page
- [ ] Week 6 to 8 items show as outlines
- [ ] Every built Azure item says "not connected yet"
- [ ] The list page still works, with the same data
- [ ] All three pieces are your own

## Close out (PC)

You edit `OVERFLOW.md` yourself: tick J10.

**`docs/live-map/README.md`**: three edits. First, below the `build-2` row in the Files table:

```markdown
| [build-3-isometric-map.md](build-3-isometric-map.md) | Step-by-step guide for part 3 |
```

Second, replace the row for part 3 in the Progress table and fill in the date:

```markdown
| 3. Isometric map | J10 | Live since ____ | [build-3-isometric-map.md](build-3-isometric-map.md) |
```

Third, at the end of the History table, with the date:

```markdown
| ____ | Part 3 live (lab-api 0.1.10). Map and list are two views of one page | One request, so they can't disagree |
| ____ | `map.yaml` is a ConfigMap in `k8s/map/`, not part of the image | A new line or planned item needs no release |
```

Lines for your log, if they fit:

```markdown
- Live map part 3 is live (lab-api 0.1.10): nodes, apps and jobs as blocks, planned Azure items as outlines, and lines for what talks to what.
- An isometric map is a grid plus one formula: x goes right and down, y goes left and down, height goes up.
- Configuration that changes more often than the code belongs in a ConfigMap. I can add a line to the map without a release.
- Kustomize puts a hash of the content in the ConfigMap name, so an edit restarts the pod by itself.
- "Not connected yet" is its own state. The map must not say up or off about something it never asked.
```

```powershell
git switch main
git pull
git switch -c lab/closeout-j10
git add OVERFLOW.md docs/live-map/README.md docs/learning/learning-week-05.md
git commit -m "Close out live map part 3"
git push -u origin lab/closeout-j10
gh pr create --fill
```

If you log this somewhere else, change that path. Then tell me it is live, and I'll bring `CLAUDE-CONTEXT.md` and `design.md` up to date.

**For J11:** your export shows one storage account and five Network Watchers without a `lifecycle` tag. The query in `design.md` leaves the watchers out, so expect one block under "unsorted": the storage account, probably the Terraform state one. It also showed nothing ephemeral, which is right after a nightly destroy.

---

# Answers

Stop here if you have not tried yet.

## You write 1

**`lab-api/app/overview_core.py`**, the function `plan_state`

```python
def plan_state(built: bool, week: int | None, area: str) -> tuple[str, str]:
    """For things in map.yaml that no source checks. Never claims up or off."""
    if not built:
        return "planned", f"Week {week}"
    if area in AZURE_AREAS:  # nothing asks Azure until J11
        return "not-connected", "not connected yet"
    return "listed", "not checked"
```

## You write 2

**`lab-api/app/map_page/map_iso.js`**, the function `cellOf`

```javascript
function cellOf(index, columns) {
  return { column: index % columns, row: Math.floor(index / columns) };
}
```

Item 14 with 6 columns: column 2, row 2. `14 % 6` is 2, and 14 divided by 6 is 2.33, which `Math.floor` turns into 2.

## You write 3

**`k8s/map/map.yaml`**

```yaml
  - { from: deployment/monitoring/prometheus-server, to: deployment/monitoring/grafana, label: metrics }
  - { from: cronjob/pulse/healthchecks-ping, to: healthchecks, label: heartbeat }
  - { from: pi-gw, to: vpn, label: VPN }
```

## The questions

- **1.3, real or made up:** only the three answers from Kubernetes, Prometheus and Kuma are made up. The rules, `map.yaml`, the page and its security headers are the real ones.
- **1.4, planned first:** App Gateway is planned **and** in Azure. If the area came first, it would say "not connected yet", as if it existed.
- **1.4, added after:** if Kubernetes is silent, we know nothing about pods. That says nothing about the plan for Week 7.
- **2.3, number 14:** column 2, row 2. That is the third block of the third row.
- **2.3, fixed columns:** a new block adds a row at most. The area never gets wider, so it can't push Azure to the side.
- **2.3, two loops:** a block in front would cover the names of the blocks behind it.
- **2.4, busy:** `homepage` and `web` are red. `lab-digest` and `pi-node2` are yellow. pi-node3 is cordoned, which someone did on purpose, so it is maintenance and not a problem.
- **3.1, a missing end:** the API marks the line `missing`. The page leaves it out and names it in yellow text below the map.
- **4.3, the name:** `map-file-` plus a hash of the content. A different file gets a different name, so the Deployment changes and the pod restarts with the new file. With a fixed name, the Deployment would not change, and nothing would restart it.
- **4.6, different from the preview:** the names, temperatures and states of nodes, apps and jobs. Everything from `map.yaml` looks the same, except pi-gw, which now has a real check.
