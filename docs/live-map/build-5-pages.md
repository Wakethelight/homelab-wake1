# Live map, part 5: Jobs, Connections and Azure (OVERFLOW J15)

The three pages from the canvas that version 2 left out:

- **Jobs:** seven days for every CronJob, and when it runs next.
- **Connections:** each path through the lab on its own row.
- **Azure:** what is built, and what comes in which week.

**Before you start:** the live map version 2 (`build-4-map-v2.md`) is live. Ops version 2 can come before or after.

- **Time:** two sessions of about an hour.
- **Cost:** free. Nothing here talks to Azure.
- **You write three pieces:** a Prometheus query (1.3), a Python function (1.4) and the paths in YAML (2.1). Answers are at the bottom.

| Session | You end with |
|---|---|
| 1. Jobs | A week of history for every job, on your PC |
| 2. Connections, Azure, and shipping it | All three pages on `https://maps.tail1e129f.ts.net` |

## What was tested, and what was not

- **Tested:** I followed this guide from a copy of version 2, with the blanks filled in. All 102 tests pass with your pinned packages. I looked at each page in Chrome at computer and phone width, also with Prometheus silent.
- **Tested against a real Prometheus 3.16.0:** the history queries, with nine days of made-up data. It has a daily job that failed once, one that runs every ten minutes, one that only you start, and a job in `kube-system` that must not show up.
- **Not tested:** the history in your own Prometheus (step 1.1 is for that), the image build, and Windows itself.

## Design

**Where does the history come from?**

| Option | Good | Bad |
|---|---|---|
| A. Ask Kubernetes for old Jobs | Exact | Only the last few are kept, and `map-reader` would need a new right |
| B. Ask Prometheus how often the "last success" time changed | No new right, seven days back | A job that you start by hand and that fails looks like "no run" |

I recommend **B**, and the steps build it. Your Prometheus keeps 7 days, so seven boxes is also the limit.

**Three things to know:**

- A box is 24 hours back from now, not a calendar day.
- The history is asked for every 5 minutes, not every 15 seconds.
- **The Azure page says nothing live yet.** Cost and session state need J11, and J11 waits for I4. The List page stays too, for the Kuma checks and data sources.

---

# Session 1: Jobs

## 1.1 Does Prometheus have the history? (node2)

```bash
ask() { kubectl get --raw "/api/v1/namespaces/monitoring/services/prometheus-server:80/proxy/api/v1/query?query=$1" | head -c 900; echo; echo; }
ask 'count(kube_cronjob_status_last_successful_time)'
ask 'count(kube_cronjob_status_last_schedule_time)'
ask 'count(kube_cronjob_next_schedule_time)'
ask 'count(kube_cronjob_status_last_successful_time%20offset%206d)'
```

**Predict:** how many of your CronJobs ever succeeded?

**Expect:** one number each, larger than zero. **If one of the first three ends in `"result":[]`, stop and paste me the output.** If only the last one is empty, Prometheus has less than six days of data. The oldest boxes then say "no data", which is fine.

## 1.2 Branch (PC)

From the repo folder:

```powershell
git switch main
git pull
git switch -c lab/map-pages
& $HOME\venvs\lab-api\Scripts\Activate.ps1
cd lab-api
python -m unittest discover -s tests -t .
```

**Expect:** `(lab-api)` in front of your prompt, and `Ran 91 tests ... OK` (106 if you did Ops version 2 first). **Everything in Session 1 runs from `lab-api`, in this one window.**

## 1.3 You write 1: a query

**Paste.** Replace the whole file, then fill in the two blanks in `fetch_history`.

`kube_cronjob_status_last_successful_time` is a time. It jumps each time the job succeeds. If you count the jumps in one day, you know how often it succeeded that day.

| Blank | Question |
|---|---|
| 1 | Which PromQL function counts how often a value changed? |
| 2 | How do you write "the last day" between the square brackets? |

Try it in Grafana first: Explore, Prometheus, Code, with `kube_cronjob_status_last_successful_time` as the metric. **Expect:** `lab-digest` gives 1, and `healthchecks-ping` a large number. Docs: <https://prometheus.io/docs/prometheus/latest/querying/functions/>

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
HISTORY_SECONDS = 300  # seven days of job history don't change every 15 seconds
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
    "mem_pct": "max by (node) (100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes))",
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
    """Calls fetch at most once per cache period and remembers the last good answer."""

    def __init__(self, name, fetch, seconds=CACHE_SECONDS):
        self.name, self.fetch, self.seconds = name, fetch, seconds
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
                self.next_try = time.monotonic() + self.seconds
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
         "schedule": c.spec.schedule, "suspended": bool(c.spec.suspend), "running": bool(c.status.active),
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


def fetch_history() -> dict:
    """{("pulse", "lab-digest"): {"days": [(due, ran), ... 7 times], "next": 1798718400}, ...}"""
    day, now = 86400, int(time.time())
    ends = [now - n * day for n in range(6, -1, -1)]  # each day is the 24 hours before one of these
    skip = 'namespace!~"' + "|".join(sorted(SKIP_NAMESPACES)) + '"'

    def per_day(metric: str) -> dict:
        span = urlencode({"query": f"____({metric}{{{skip}}}[____])", "start": ends[0], "end": now, "step": day})
        rows = get_json(f"{PROMETHEUS_URL}/api/v1/query_range?{span}")["data"]["result"]
        return {(r["metric"]["namespace"], r["metric"]["cronjob"]): {int(t): int(float(v)) for t, v in r["values"]}
                for r in rows}

    due = per_day("kube_cronjob_status_last_schedule_time")
    ran = per_day("kube_cronjob_status_last_successful_time")
    if not due and not ran:
        raise LookupError("no CronJobs in Prometheus")
    planned = {(r["metric"]["namespace"], r["metric"]["cronjob"]): int(float(r["value"][1]))
               for r in prometheus(f"kube_cronjob_next_schedule_time{{{skip}}}")}
    return {key: {"days": [(due.get(key, {}).get(t), ran.get(key, {}).get(t)) for t in ends], "next": planned.get(key)}
            for key in due.keys() | ran.keys()}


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
HISTORY = Source("job history", fetch_history, HISTORY_SECONDS)

app = FastAPI(title="Lab map", docs_url=None, redoc_url=None, openapi_url=None)


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


@app.get("/api/v1/overview")
def overview() -> dict:
    result = overview_core.build(CLUSTER.read(), METRICS.read(), MONITORS.read(), datetime.now(UTC),
                                 plan=PLAN.read(), pods=PODS.read(), ops={v: k for k, v in SERVICES.items()},
                                 history=HISTORY.read())
    return {**result, "ops_url": OPS_URL}


# The page: plain files next to this one, in map_page/. Only the paths listed here are served.
PAGE_DIR = Path(__file__).parent / "map_page"
PAGE_FILES = {"/": "map_page.html"} | {f"/{name}": name for name in (
        "map_page.css", "map_page.js", "map_bar.js", "map_iso.css", "map_iso.js", "map_info.js", "map_nodes.js",
    "map_more.css", "map_jobs.js", "map_paths.js", "map_azure.js")}
PAGE_HEADERS = {
    "Cache-Control": "no-cache",  # after a release, the browser must not keep the old page
    "Content-Security-Policy": "default-src 'self'",  # run only our own files, no inline scripts
}


def page(request: Request) -> FileResponse:
    return FileResponse(PAGE_DIR / PAGE_FILES[request.url.path], headers=PAGE_HEADERS)


for path in PAGE_FILES:  # one list decides what is served, so a file can't be forgotten
    app.get(path)(page)
```

- Why does it ask for the schedule times too, and not only the successes?

## 1.4 You write 2: `day_state`

**Paste.** Replace the whole file, then fill in the four blanks in `day_state`.

`due` is how often the job was started that day, and `ran` is how often it succeeded.

| Blank | Question |
|---|---|
| 1 | Nothing was due, and it also didn't succeed. How many successes is that? |
| 2 | It was due, but never succeeded. Which word from `DAY_WORDS` in `map_jobs.js` (step 1.5) fits? |
| 3 | Some runs are missing. One may still be running, so one missing run is fine. More than how many is not? |
| 4 | Everything else is good. Which word? |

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

NO_DAYS = [(None, None)] * 7


def day_state(due: int | None, ran: int | None) -> str:
    """One day of a CronJob: how often it was due, and how often it succeeded."""
    if due is None and ran is None:
        return "unknown"
    due, ran = due or 0, ran or 0  # only one of them missing means: that never happened yet
    if due == 0 and ran == ____:
        return "none"
    if ran == 0:
        return ____
    if due - ran > ____:  # one may still be running, or fall on the edge of the day
        return "partly"
    return ____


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
                  "week": i.get("week"), "check": i.get("check"), "shape": i.get("shape"), "note": i.get("note", "")} for i in raw["items"]]
        lines = [{"from": n["from"], "to": n["to"], "label": n.get("label", ""), "path": n.get("path", "Other")} for n in raw["lines"]]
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
                      "area": p["area"], "state": state, "detail": detail, "shape": p["shape"], "note": p["note"]})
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
          plan: dict | None = None, pods: dict | None = None, ops: dict | None = None,
          history: dict | None = None) -> dict:
    """Each argument is one source: {"ok": bool, "age_seconds": int | None, "value": ...}.

    When a source stops answering, ok is False and value is the last good answer (or None).
    """
    facts = cluster["value"] or {"nodes": [], "deployments": [], "cronjobs": []}
    readings = metrics["value"] or {}
    past = (history["value"] or {}) if history else {}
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
        run = past.get((c["namespace"], c["name"]), {})
        age = None if c["last_success"] is None else int((now - c["last_success"]).total_seconds())
        items.append(_item("cronjob", c["name"], c["namespace"], state, last_success=c["last_success"], last_success_ago=age_text(age),
                           schedule=c.get("schedule", ""), next_run=None if c["suspended"] else run.get("next"),
                           days=[day_state(due, ran) for due, ran in run.get("days", NO_DAYS)]))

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
    if history is not None:
        sources["job history"] = history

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

- When is a day `unknown`, and when is it `none`?

**Check both pastes.** They replace whole files, so make sure that nothing newer got lost:

```powershell
git diff --stat app/overview.py app/overview_core.py
```

**Expect:** about 64 insertions and 14 deletions. Many more deletions means that your file had changes this guide doesn't know. Then run `git restore` on that file and ask me.

## 1.5 The pages

**Paste.** Three new scripts and one new stylesheet.

**`lab-api/app/map_page/map_jobs.js`**

```javascript
"use strict";
// The Jobs page: seven days for every CronJob, and when it runs next.

const DAY_WORDS = { ran: "ran", failed: "failed", partly: "some runs failed", none: "no run", unknown: "no data" };
const LONG = { timeZone: "America/New_York", weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit" };

function dayStrip(days) {
  const strip = element("div", "", "days");
  strip.setAttribute("role", "img");
  strip.setAttribute("aria-label", `Oldest first: ${days.map((d) => DAY_WORDS[d]).join(", ") || "no data"}`);
  days.forEach((day, n) => {
    const box = element("span", "", day);
    const ago = days.length - 1 - n;
    box.title = `${ago === 0 ? "Last 24 hours" : `${ago} ${ago === 1 ? "day" : "days"} earlier`}: ${DAY_WORDS[day]}`;
    strip.append(box);
  });
  return strip;
}

function jobRow(body, job) {
  const line = body.insertRow();
  line.className = job.state;
  const next = job.next_run ? new Date(job.next_run * 1000).toLocaleString("en-US", LONG) : "started by hand";
  for (const text of [job.name, job.namespace, job.schedule]) line.insertCell().textContent = text;
  line.insertCell().append(dayStrip(job.days));
  for (const text of [job.last_success_ago, next, job.detail]) line.insertCell().textContent = text;
}

function drawJobs(data) {
  const table = element("table", "", "wide");
  const head = table.createTHead().insertRow();
  for (const text of ["Job", "Namespace", "Schedule (UTC)", "Last 7 days", "Last success", "Next run (Eastern)", "Now"]) {
    head.append(element("th", text));
  }
  const body = table.createTBody();
  const jobs = data.items.filter((i) => i.kind === "cronjob");
  // Jobs on a schedule first, then the ones you start yourself.
  jobs.sort((a, b) => (a.state === "off") - (b.state === "off"));
  for (const job of jobs) jobRow(body, job);

  const legend = element("p", "", "legend");
  for (const [state, words] of Object.entries(DAY_WORDS)) {
    const key = element("span", words);
    const box = dayStrip([state]);
    key.prepend(box);
    legend.append(key);
  }
  const scroll = element("div", "", "scroll");
  scroll.append(table);
  $("jobs-view").replaceChildren(element("h2", "Jobs"), scroll, legend);
}
```

**`lab-api/app/map_page/map_paths.js`**

```javascript
"use strict";
// The Connections page: every path of map.yaml on its own row.

// Lines that follow each other become one chain: a → b, b → c gives [a, b, c].
function chains(lines) {
  const found = [];
  for (const line of lines) {
    const last = found[found.length - 1];
    if (last && last[last.length - 1].to === line.from) last.push(line);
    else found.push([line]);
  }
  return found;
}

function endBox(id, data) {
  const item = data.items.find((i) => i.id === id);
  const tile = TILES[id];
  const area = item ? item.area : tile ? id : "home";
  const box = element("div", "", `end ${area} ${item ? item.state : ""}`);
  box.append(element("strong", item?.name || tile?.title || id), element("small", item ? item.detail : tile ? "whole area" : "not found"));
  return box;
}

function arrow(label) {
  const box = element("div", label, "arrow");
  box.append(element("span", "→"));
  return box;
}

function drawPaths(data) {
  const paths = {};
  for (const line of data.lines) (paths[line.path] ||= []).push(line);
  const sections = Object.entries(paths).map(([name, lines]) => {
    const section = element("section", "", "path");
    const rowsBox = element("div");
    for (const chain of chains(lines)) {
      const row = element("div", "", "chain");
      row.append(endBox(chain[0].from, data));
      for (const line of chain) row.append(arrow(line.label), endBox(line.to, data));
      rowsBox.append(row);
    }
    section.append(element("h3", name), rowsBox);
    return section;
  });
  $("paths-view").replaceChildren(element("h2", "Connections"),
    element("p", "How things are wired, from map.yaml. This is not live traffic.", "hint"), ...sections);
}
```

**`lab-api/app/map_page/map_azure.js`**

```javascript
"use strict";
// The Azure page: what exists, and what comes in which week. All of it from map.yaml, until J11.

function azureCard(item) {
  const box = element("div", "", `end ${item.area} ${item.state}`);
  box.append(element("strong", item.name), element("small", item.note || item.detail));
  return box;
}

function azureGroup(title, hint, items) {
  const section = element("section");
  const cards = element("div", "", "cards");
  cards.append(...items.map(azureCard));
  section.append(element("h3", title), element("p", hint, "hint"), cards);
  return section;
}

function drawAzure(data) {
  const built = (area) => data.items.filter((i) => i.area === area && i.state !== "planned");
  const weeks = {};
  for (const item of data.items.filter((i) => i.state === "planned")) (weeks[item.detail] ||= []).push(item);
  const later = Object.keys(weeks).sort((a, b) => parseInt(a.slice(5), 10) - parseInt(b.slice(5), 10));

  const today = element("div", "", "columns");
  today.append(azureGroup("Core", "Always on, from lab-core", built("core")),
    azureGroup("Ephemeral", "Destroyed every night, from lab-ephemeral", built("ephemeral")));
  const plan = element("div", "", "columns");
  plan.append(...later.map((week) => azureGroup(week, "Planned", weeks[week])));
  $("azure-view").replaceChildren(element("h2", "Azure"),
    element("p", "Built items are not connected yet: nothing asks Azure until J11, so this page can't say up or off.", "hint"),
    today, element("h2", "Coming next"), later.length ? plan : element("p", "Nothing planned in map.yaml."));
}
```

**`lab-api/app/map_page/map_more.css`**

```css
/* Jobs, Connections and Azure. Colors come from map_page.css, area colors from map_iso.css. */
#jobs-view, #paths-view, #azure-view { display: grid; gap: 18px; }
#jobs-view h2, #paths-view h2, #azure-view h2 { margin-top: 4px; }
#paths-view .hint, #azure-view .hint { margin: 0; font-size: 14px; }

.scroll { overflow-x: auto; }
.wide { min-width: 980px; font-size: 15px; }
.wide td { padding: 12px 14px 12px 0; }
.days { display: inline-flex; gap: 5px; vertical-align: middle; }
.days span { box-sizing: border-box; width: 16px; height: 16px; background: var(--home); }
.days .failed { background: var(--down); outline: 2px solid var(--down); }
.days .partly { background: linear-gradient(135deg, var(--home) 50%, var(--warn) 50%); }
.days .none { background: none; border: 1px solid var(--edge); }
.days .unknown { background: none; border: 1px dashed var(--edge); }
.legend { display: flex; flex-wrap: wrap; gap: 8px 22px; color: var(--muted); font-size: 14px; }
.legend .days { margin-right: 8px; }

.path { display: grid; grid-template-columns: 170px minmax(0, 1fr); gap: 10px 24px; padding: 16px 0; border-top: 1px solid var(--rule); }
.path h3, #azure-view h3 { margin: 0; font-size: 18px; }
.path > div { display: grid; gap: 12px; }
.chain { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
.arrow { display: grid; justify-items: center; min-width: 96px; color: var(--muted); font-size: 13px; }
.arrow span { font-size: 20px; line-height: 1; }
.end { min-width: 170px; padding: 10px 14px; border: 1.5px solid var(--ink); border-radius: 3px; background: var(--panel); }
.end strong, .end small { display: block; }
.end small { color: var(--muted); font-size: 13px; }
.end.planned, .end.off { border-color: var(--muted); border-style: dashed; background: none; }
.end.down { border-color: var(--down); }
.end.warn { border-color: var(--warn); }
@media (max-width: 700px) { .path { grid-template-columns: minmax(0, 1fr); } }

.columns { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(320px, 100%), 1fr)); gap: 24px 32px; }
.columns section { display: grid; gap: 10px; align-content: start; }
.cards { display: grid; grid-template-columns: repeat(auto-fill, minmax(190px, 1fr)); gap: 10px; }
```

- `chains` joins two lines only when the first ends where the next begins. What does that do to the Deploy path, GitHub to core and GitHub to ephemeral?

**`lab-api/app/map_page/map_page.html`**: replace the whole file.

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#101214">
  <title>Wake Lab</title>
  <link rel="stylesheet" href="/map_page.css">
  <link rel="stylesheet" href="/map_iso.css">
  <link rel="stylesheet" href="/map_more.css">
  <script src="/map_bar.js" defer></script>
  <script src="/map_info.js" defer></script>
  <script src="/map_iso.js" defer></script>
  <script src="/map_nodes.js" defer></script>
  <script src="/map_jobs.js" defer></script>
  <script src="/map_paths.js" defer></script>
  <script src="/map_azure.js" defer></script>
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
      <a id="jobs-link" href="#jobs">Jobs</a>
      <a id="paths-link" href="#paths">Connections</a>
      <a id="azure-link" href="#azure">Azure</a>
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

  <!-- map_jobs.js, map_paths.js and map_azure.js fill one each. -->
  <main id="jobs-view" hidden></main>
  <main id="paths-view" hidden></main>
  <main id="azure-view" hidden></main>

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

**`lab-api/app/map_page/map_page.js`**: two edits.

1. Replace the line that starts with `const VIEWS =` with:

```javascript
const VIEWS = ["map", "nodes", "jobs", "paths", "azure", "list"];
```

2. At the end of `draw`, change `[drawBar, drawMap, drawNodes]` to:

```javascript
[drawBar, drawMap, drawNodes, drawJobs, drawPaths, drawAzure]
```

**`lab-api/app/map_page/map_info.js`**: directly above the line that starts with `const inOps =`, add:

```javascript
  if (name === "core" || name === "ephemeral") parts.push(linkButton("Open the Azure page", "#azure"));
  if (name === "home" || name === "outside") parts.push(linkButton("Open the Connections page", "#paths"));
```

**`lab-api/preview.py`**: replace the whole file.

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
             "schedule": "0 12 * * *",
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
    def history():
        good, days = [(1, 1)] * 7, {}
        for n, name in enumerate(JOBS):
            key = tuple(name.split("/"))
            week = [(0, 0)] * 7 if name in SUSPENDED else [(1, 0) if day == 6 and n == 1 and mode == "busy" else d for day, d in enumerate(good)]
            days[key] = {"days": week, "next": int((datetime.now(UTC) + timedelta(hours=n + 1)).timestamp())}
        return days

    overview.HISTORY.fetch = silent if mode == "silent" else history
    overview.MONITORS.fetch = silent if mode == "silent" else lambda: [
        {"id": n, "name": name, "status": 1} for n, name in enumerate(CHECKS, start=1)]


if __name__ == "__main__":
    chosen = sys.argv[1] if len(sys.argv) > 1 else "good"
    if chosen not in ("good", "busy", "new-app", "many", "silent"):
        sys.exit(__doc__)
    use(chosen)
    uvicorn.run(overview.app, host="127.0.0.1", port=8000, log_level="warning")
```

**`lab-api/tests/test_history.py`**: new file.

```python
"""Seven days of job history, and the paths of map.yaml. No cluster needed."""

import unittest
from datetime import UTC, datetime
from pathlib import Path
from unittest.mock import patch

import yaml

from app import overview
from app.overview_core import build, check_plan, day_state

NOW = datetime(2026, 12, 30, 12, 0, tzinfo=UTC)
MAP_FILE = Path(__file__).resolve().parents[2] / "k8s" / "map" / "map.yaml"


class DayState(unittest.TestCase):
    def check(self, expected, due, ran):
        self.assertEqual(day_state(due, ran), expected)

    def test_no_data_is_not_a_failure(self):
        self.check("unknown", None, None)

    def test_a_day_without_a_run(self):
        self.check("none", 0, 0)

    def test_a_daily_job(self):
        self.check("ran", 1, 1)
        self.check("failed", 1, 0)

    def test_a_job_every_five_minutes(self):
        self.check("ran", 288, 288)
        self.check("ran", 288, 287)  # one is still running
        self.check("partly", 288, 270)

    def test_started_by_hand(self):
        self.check("ran", 0, 1)
        self.check("ran", None, 1)  # the schedule itself never started it

    def test_never_succeeded(self):
        self.check("failed", 1, None)


class History(unittest.TestCase):
    def job(self, suspended=False, history=None):
        facts = {"nodes": [], "deployments": [], "cronjobs": [
            {"name": "digest", "namespace": "pulse", "suspended": suspended, "running": False, "schedule": "0 12 * * *",
             "last_schedule": None, "last_success": None}]}
        good = {"ok": True, "age_seconds": 0}
        return build({**good, "value": facts}, {**good, "value": {}}, {**good, "value": []}, NOW,
                     history={**good, "value": history})["items"][0]

    def test_the_week_ends_up_on_the_job(self):
        job = self.job(history={("pulse", "digest"): {"days": [(1, 1)] * 6 + [(1, 0)], "next": 123}})
        self.assertEqual((job["days"], job["next_run"]), (["ran"] * 6 + ["failed"], 123))

    def test_a_suspended_job_has_no_next_run(self):
        self.assertIsNone(self.job(True, {("pulse", "digest"): {"days": [], "next": 123}})["next_run"])

    def test_silence_gives_an_empty_week(self):
        self.assertEqual(self.job()["days"], ["unknown"] * 7)

    def test_no_answer_counts_as_silence(self):
        with patch("app.overview.get_json", return_value={"data": {"result": []}}), self.assertRaises(LookupError):
            overview.fetch_history()


class Paths(unittest.TestCase):
    def test_every_line_has_a_path(self):
        lines = check_plan(yaml.safe_load(MAP_FILE.read_text(encoding="utf-8")))["lines"]
        self.assertEqual([f"{n['from']} -> {n['to']}" for n in lines if n["path"] == "Other"], [])


if __name__ == "__main__":
    unittest.main()
```

## 1.6 Look at it

```powershell
python -m unittest discover -s tests -t .
python preview.py busy
```

**Expect:** 11 tests more than in 1.2, and **one failure:** `test_every_line_has_a_path`. That is Session 2. Any other failure is a blank in `day_state`.

Open `http://localhost:8000/#jobs`.

- Six jobs with a week of grey boxes, and four suspended ones with empty boxes.
- `lab-digest` has a red box on the right, for today.
- The next runs are in Eastern time. The preview makes the times and schedules up.

**Break it on purpose.** Ctrl+C, then:

```powershell
python preview.py silent
```

**Predict:** Prometheus never answered. Are the boxes red? **Expect:** no, they are dashed, for "no data". Silence is not a failure.

Ctrl+C, then commit:

```powershell
cd ..
git add docs/live-map/build-5-pages.md
git add lab-api/app/overview.py
git add lab-api/app/overview_core.py
git add lab-api/app/map_page/map_jobs.js
git add lab-api/app/map_page/map_paths.js
git add lab-api/app/map_page/map_azure.js
git add lab-api/app/map_page/map_more.css
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.js
git add lab-api/app/map_page/map_info.js
git add lab-api/preview.py
git add lab-api/tests/test_history.py
git status --short
git commit -m "Live map: Jobs page, and the files for Connections and Azure"
```

Skip the first `git add` if the guide is already in `main`.

**Session 1 done:** you can see at a glance which job had a bad day.

---

# Session 2: Connections, Azure, and shipping it

Open PowerShell in the repo folder and run the `Activate.ps1` line from 1.2. **This session runs from the repo folder.**

## 2.1 You write 3: the paths

**`k8s/map/map.yaml`**: replace everything from `lines:` to the end of the file. Then fill in the four blanks. If you added lines of your own since version 2, keep them, and give each a `path`.

```yaml
lines:
  - { from: deployment/kuma/uptime-kuma, to: discord, label: alerts, path: Alerts }
  - { from: deployment/monitoring/prometheus-server, to: deployment/monitoring/grafana, label: metrics, path: Metrics }
  - { from: cronjob/triage/triage, to: foundry, label: evidence, path: Triage }
  - { from: foundry, to: cronjob/triage/triage, label: answer, path: Triage }
  - { from: cronjob/triage/triage, to: discord, label: likely cause, path: Triage }
  - { from: cronjob/pulse/healthchecks-ping, to: healthchecks, label: heartbeat, path: Dead-man switch }
  - { from: github, to: core, label: Terraform, path: Deploy }
  - { from: github, to: ephemeral, label: Terraform, path: Deploy }
  - { from: pi-gw, to: vpn, label: VPN, path: Hybrid link }
  - { from: deployment/homepage/homepage, to: deployment/pulse/lab-api, label: reads status, path: ____ }
  - { from: deployment/homepage/homepage, to: deployment/kuma/uptime-kuma, label: reads checks, path: ____ }
  - { from: deployment/map/map-api, to: deployment/monitoring/prometheus-server, label: reads metrics, path: ____ }
  - { from: deployment/map/map-api, to: deployment/kuma/uptime-kuma, label: reads checks, path: ____ }
```

Add these two comment lines above `lines:`, so you still know next year what the new words are for:

```yaml
# path: lines with the same path share a row on the Connections page, in the order they have here.
# note: a few words for the Azure page.
```

- The two lines from `homepage` belong on one row together, and so do the two from `map-api`. Pick a name for each row.
- New is the line back from Foundry. The path now reads: evidence, answer, likely cause.

## 2.2 A few words for each Azure item

**Paste.** This adds a `note` to the Azure items in `map.yaml`. Items it can't find are skipped, and running it twice changes nothing.

```powershell
$notes = [ordered]@{
  "postgres" = "keeps the triage results"
  "network" = "2 virtual networks, peered"
  "dns" = "3 private zones"
  "vault" = "private access only"
  "foundry" = "the triage model"
  "vault-reader" = "lets AKS read the vault"
  "aks" = "private cluster"
  "nva" = "routes traffic from the spoke"
  "test-vm" = "checks paths and names"
  "vault-pe" = "private link to the vault"
  "appgw" = "firewall in front of AKS"
  "vpn" = "joins pi-gw to Azure"
  "resolver" = "names in both directions"
  "foundry-pe" = "private access to the model"
  "apim" = "gateway in front of the model"
}
$path = Join-Path (Get-Location) "k8s\map\map.yaml"
$text = [IO.File]::ReadAllText($path)
foreach ($id in $notes.Keys) {
  $line = "(?m)^(  - \{ id: $id, (?!.*note:).*?) \}"
  $text = $text -replace $line, ('$1, note: "' + $notes[$id] + '" }')
}
[IO.File]::WriteAllText($path, $text)
git diff --stat k8s/map/map.yaml
```

**Expect:** about 30 changed lines: 15 items, and the lines from 2.1. Look at `git diff k8s/map/map.yaml`: each item only gets longer.

## 2.3 Look at it

```powershell
cd lab-api
python -m unittest discover -s tests -t .
python preview.py
```

**Expect:** all tests pass now.

- `#paths`: eight rows. Triage is a chain of four boxes. The VPN gateway is dashed, because it is planned.
- `#azure`: Core, Ephemeral, then Week 6, 7 and 8. Everything that is built has a colored edge.
- On the map, click Azure core. The info box has a button to the Azure page.

Ctrl+C, then `cd ..`

## 2.4 The version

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

## 2.5 Pull request (PC)

```powershell
git add k8s/map/map.yaml
git add k8s/lab-api-image/kustomization.yaml
git add docs/week-06.md
git status --short
git commit -m "Live map: Jobs, Connections and Azure pages"
git push -u origin lab/map-pages
gh pr create --fill
gh pr checks --watch
```

**Predict:** `versions` and `test` are green, `image` is skipped. Then:

```powershell
gh pr merge --squash --delete-branch
gh run watch
```

Pick the `lab-api` run on `main`, and **wait for `image` to go green.**

## 2.6 Deploy and open it (node2)

```bash
cd ~/homelab-wake1 && git pull   # or wherever your clone is
for app in pulse ops map triage; do bash k8s/$app/apply.sh --release || break; done
```

Open `https://maps.tail1e129f.ts.net/#jobs`.

**Predict:** which of your jobs had a bad day this week?

**Expect:** your real schedules and a real week. Check one against `kubectl get cronjob -A`. A suspended job that you started by hand has a grey box on that day.

## If something goes wrong

| You see | Likely cause | Do this |
|---|---|---|
| All boxes are dashed | Prometheus is silent, or the query has a typo | List page, Data sources, `job history`. Then try the query in Grafana |
| Only the oldest boxes are dashed | Prometheus has less than a week of data | Wait |
| A new page is empty | An error in its script | F12, Console. The first red line names the file |
| A row called **Other** | A line in `map.yaml` without a `path` | Add one. This needs only a merge and `bash k8s/map/apply.sh` |
| A box says `not found` | An id in `lines:` that doesn't exist right now | Compare it with the List page |

**Rolling back:** put the old `newTag` back, merge, then `apply.sh --release`. The old version ignores `path` and `note`, so `map.yaml` can stay.

## Done when

- [ ] Every job shows a real week
- [ ] No row is called Other
- [ ] The Azure page matches what you have built
- [ ] All three pieces are your own

## Close out (PC)

- **`OVERFLOW.md`:** tick J15 and point it to `docs/live-map/build-5-pages.md`. Change its "Done when" to "Jobs, Connections and Azure each have a page", because the List page stays. Add to J11: "Show cost and session state on the Azure page."
- **`docs/live-map/README.md`:** set this part to live, with the date and version.
- Lines for your log, if they fit:

```markdown
- The live map has Jobs, Connections and Azure pages. Jobs shows a week of history for every CronJob.
- `changes()` counts how often a metric changed. On a "last success" time, that is the number of successes.
- No data and no run are two different things, so they look different on the page.
```

```powershell
git switch main
git pull
git switch -c lab/closeout-map-pages
git add OVERFLOW.md docs/live-map/README.md docs/learning/learning-week-05.md
git commit -m "Close out the Jobs, Connections and Azure pages"
git push -u origin lab/closeout-map-pages
gh pr create --fill
```

Change the log path if you write in another week's file. Then ask me to update `CLAUDE-CONTEXT.md`.

---

# Answers

Stop here if you have not tried yet.

## You write 1

**`lab-api/app/overview.py`**, in `fetch_history`

```python
        span = urlencode({"query": f"changes({metric}{{{skip}}}[1d])", "start": ends[0], "end": now, "step": day})
```

## You write 2

**`lab-api/app/overview_core.py`**

```python
def day_state(due: int | None, ran: int | None) -> str:
    """One day of a CronJob: how often it was due, and how often it succeeded."""
    if due is None and ran is None:
        return "unknown"
    due, ran = due or 0, ran or 0  # only one of them missing means: that never happened yet
    if due == 0 and ran == 0:
        return "none"
    if ran == 0:
        return "failed"
    if due - ran > 1:  # one may still be running, or fall on the edge of the day
        return "partly"
    return "ran"
```

## You write 3

**`k8s/map/map.yaml`**, the last four lines

```yaml
  - { from: deployment/homepage/homepage, to: deployment/pulse/lab-api, label: reads status, path: Homepage }
  - { from: deployment/homepage/homepage, to: deployment/kuma/uptime-kuma, label: reads checks, path: Homepage }
  - { from: deployment/map/map-api, to: deployment/monitoring/prometheus-server, label: reads metrics, path: Live map }
  - { from: deployment/map/map-api, to: deployment/kuma/uptime-kuma, label: reads checks, path: Live map }
```

Other names are fine, as long as both lines of a pair have the same one.

## The questions

- **1.3, both times:** without a success you only know that it didn't succeed. The schedule tells you whether it should have.
- **1.4, `unknown` or `none`:** `unknown` means that Prometheus has no numbers for that day. `none` means that it has them, and nothing was due.
- **1.5, `chains`:** two rows under one heading. The second line doesn't start where the first one ends.
- **2.2, twice:** the script skips items that already have a note.
