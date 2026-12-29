# Live map, part 1: the overview API (OVERFLOW J8)

One JSON answer that describes the whole Pi side of the lab: nodes, Deployments, CronJobs, temperature, disk and Kuma monitors. J9 (list page) and J10 (isometric map) only draw what this returns.

- **Time:** about two 1-hour sessions. Session 1 is steps 1 to 5 (code, merged). Session 2 is steps 6 to 8 (cluster).
- **Cost:** free. No Azure in this part.
- **You write two pieces yourself:** one Python function (step 3) and one RBAC rule block (step 4). Answers are at the bottom.
- **Tested before you got it:** the finished Python and all tests with your pinned packages, plus one run against a fake Kubernetes API, Prometheus and Kuma, including all three going silent. **Not tested:** your real cluster. Steps 1 and 7 are for that.

## Design, and your ADR

**Problem:** the map needs facts from three places, has no login, must not leak a sandbox answer, and must not say "everything is fine" when a source is silent.

| Option | Good | Bad |
|---|---|---|
| A. Add it to the running lab-api | Least work | A pod has one ServiceAccount, so `pulse-reader` would have to be widened, and the digest uses it too |
| B. Own Deployment, same image, own account | Same build and pattern as the ops console. Later the Azure credential (J11) stays away from the digest | One more small pod |
| C. Let the browser call Prometheus and Kuma | No backend | Every viewer needs a route to every tool, and Azure could never work this way |

I recommend **B**, and the steps build it. Write your own pick in `docs/adr/0009-map-api.md` (problem, pick, why not the others; 10 lines is enough).

**Changes from [design.md](design.md), found while building this:**

- **Replica counts are not enough for the sandbox.** With `bad-selector`, `bad-targetport` and `deny-all-netpol`, every pod stays Ready. So the API also asks the sandbox app for `/healthz`.
- **Counts can give an answer away.** "0 of 0 ready" means `scaled-to-zero`. The sandbox block only ever says "not answering", "rollout not finished" or "answering".
- **No access to pods.** Deployment status covers it, and a pod's `ImagePullBackOff` would be a spoiler.
- **New state, `maintenance`.** A cordoned node, or a Kuma maintenance window, is not listed as a problem.

## 1. Check the two sources first (node2)

If the data is not there, the code cannot help.

```bash
kubectl get --raw '/api/v1/namespaces/monitoring/services/prometheus-server:80/proxy/api/v1/query?query=max%20by%20(node)%20(node_thermal_zone_temp)'; echo
for s in lab apps gw; do kubectl get --raw "/api/v1/namespaces/kuma/services/uptime-kuma:3001/proxy/api/status-page/$s" | head -c 300; echo; done
```

- **Predict:** the first prints three results, with `"node":"pi-node1"` to `3` and a temperature in Celsius.
- **Predict:** the loop prints JSON three times, each with a `config` or `publicGroupList` part.
- **If the temperature list is empty, or a page says not found, stop and paste me the output.** Neither contains a secret.

## 2. Branch

```powershell
git switch main
git pull
git switch -c lab/map-api
```

## 3. The Python

**`lab-api/app/overview_core.py`** holds the rules. It has no network code, so the tests are fast.

<!-- file: lab-api/app/overview_core.py -->
```python
"""Pure logic for the live map: turn facts from each source into one overview.

No Kubernetes and no network here, so the tests run without a cluster.
Every rule returns (state, detail). States: up, warn, down, maintenance, off, unknown.
"""

from datetime import datetime, timedelta

# Display colors only. These never send an alert: Kuma and Grafana own alerting.
TEMP_WARN_C = 75
DISK_WARN_PCT = 80
RUNNING_GRACE = timedelta(minutes=10)

KUMA_STATES = {0: "down", 1: "up", 2: "warn", 3: "maintenance"}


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
    raise NotImplementedError  # you write this, see step 3


def _item(kind: str, name: str, namespace: str | None, state: tuple[str, str], **extra) -> dict:
    parts = [kind, namespace, name] if namespace else [kind, name]
    return {"id": "/".join(parts), "kind": kind, "name": name, "namespace": namespace,
            "area": "home", "state": state[0], "detail": state[1], **extra}


def build(cluster: dict, metrics: dict, monitors: dict, now: datetime) -> dict:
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
        items.append(_item("cronjob", c["name"], c["namespace"], state, last_success=c["last_success"]))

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
        "sources": {k: {"ok": s["ok"], "age_seconds": s["age_seconds"]} for k, s in sources.items()},
        "items": items,
        "monitors": checks,
    }
```

### You write: `cronjob_state`

Replace the `raise NotImplementedError` line. Return a pair such as `"off", "suspended"`. Check in this order, because the first match wins:

1. Suspended: `off`.
2. Never scheduled (`last_schedule` is `None`): `off`.
3. It has succeeded, at or after the last schedule: `up`.
4. It is running and was scheduled less than `RUNNING_GRACE` ago: `up`.
5. Anything else: `warn`.

Hints:

- `last_success` can be `None`, and Python raises an error if you compare `None` with a date. Check for `None` first.
- Subtracting two datetimes gives a `timedelta`, which you can compare with `RUNNING_GRACE`.
- **Think about it:** why does rule 4 need the time limit? (A pod that never starts would otherwise count as "running" forever.)

**`lab-api/app/overview.py`** collects the facts and serves them.

<!-- file: lab-api/app/overview.py -->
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
from urllib.parse import urlencode
from urllib.request import urlopen

from fastapi import FastAPI

from app import overview_core

TIMEOUT_SECONDS = 4
CACHE_SECONDS = 15  # many page views, at most one round of calls every 15 seconds

PROMETHEUS_URL = os.environ.get("PROMETHEUS_URL", "http://prometheus-server.monitoring.svc.cluster.local")
KUMA_URL = os.environ.get("KUMA_URL", "http://uptime-kuma.kuma.svc.cluster.local:3001")
KUMA_SLUGS = os.environ.get("KUMA_SLUGS", "lab,apps,gw").split(",")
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


CLUSTER = Source("kubernetes", fetch_cluster)
METRICS = Source("prometheus", fetch_metrics)
MONITORS = Source("kuma", fetch_monitors)

app = FastAPI(title="Lab map", docs_url=None, redoc_url=None, openapi_url=None)


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


@app.get("/api/v1/overview")
def overview() -> dict:
    return overview_core.build(CLUSTER.read(), METRICS.read(), MONITORS.read(), datetime.now(UTC))
```

Read `Source` closely. It is the most useful idea here: remember the last good answer and how old it is, and be honest when the source goes quiet.

**`lab-api/tests/test_overview.py`**

<!-- file: lab-api/tests/test_overview.py -->
```python
"""Rules and failure behavior of the live map API. No cluster needed."""

import json
import unittest
from datetime import UTC, datetime, timedelta

from fastapi.encoders import jsonable_encoder

from app import overview
from app.overview_core import build, cronjob_state, deployment_state, node_state

NOW = datetime(2026, 12, 28, 12, 0, tzinfo=UTC)


def ago(**kwargs):
    return NOW - timedelta(**kwargs)


def source(value, ok=True, age=0):
    return {"ok": ok, "age_seconds": age, "value": value}


def web(answers=True, settled=True, want=2, ready=2):
    return {"name": "web", "namespace": "sandbox", "want": want, "ready": ready,
            "settled": settled, "answers": answers}


def cluster(*deployments):
    return {"nodes": [{"name": "pi-node1", "ready": True, "cordoned": False}],
            "deployments": list(deployments), "cronjobs": []}


HOT = {"pi-node1": {"temp_c": 90.0, "disk_pct": 20.0}}
COOL = {"pi-node1": {"temp_c": 50.0, "disk_pct": 20.0}}


class CronJobRules(unittest.TestCase):
    def check(self, expected, suspended=False, running=False, schedule=None, success=None):
        self.assertEqual(cronjob_state(suspended, running, schedule, success, NOW)[0], expected)

    def test_suspended_is_off_even_if_the_last_run_failed(self):
        self.check("off", suspended=True, schedule=ago(days=1))

    def test_never_scheduled_is_off(self):
        self.check("off")

    def test_success_after_the_last_schedule_is_up(self):
        self.check("up", schedule=ago(minutes=5), success=ago(minutes=4))

    def test_a_run_in_progress_is_up(self):
        self.check("up", running=True, schedule=ago(minutes=1), success=ago(days=7))

    def test_finished_without_success_is_a_warning(self):
        self.check("warn", schedule=ago(minutes=1), success=ago(days=1))

    def test_never_succeeded_is_a_warning(self):
        self.check("warn", schedule=ago(hours=1))

    def test_a_stuck_run_is_a_warning(self):
        self.check("warn", running=True, schedule=ago(minutes=30), success=ago(days=1))


class OtherRules(unittest.TestCase):
    def test_nodes(self):
        self.assertEqual(node_state(True, False, 50, 20)[0], "up")
        self.assertEqual(node_state(True, False, 80, 20)[0], "warn")
        self.assertEqual(node_state(True, False, 50, 81)[0], "warn")
        self.assertEqual(node_state(False, False, None, None)[0], "down")
        self.assertEqual(node_state(False, True, None, None)[0], "maintenance")

    def test_deployments(self):
        self.assertEqual(deployment_state(1, 1, True)[0], "up")
        self.assertEqual(deployment_state(2, 1, False)[0], "warn")
        self.assertEqual(deployment_state(2, 2, False)[0], "warn")
        self.assertEqual(deployment_state(1, 0, False)[0], "down")
        self.assertEqual(deployment_state(0, 0, True)[0], "off")


class Build(unittest.TestCase):
    def item(self, result, item_id):
        return next(i for i in result["items"] if i["id"] == item_id)

    def test_all_good(self):
        r = build(source(cluster(web())), source(COOL), source([{"id": 1, "name": "gw", "status": 1}]), NOW)
        self.assertEqual((r["status"], r["problems"]), ("up", []))

    def test_sandbox_faults_show_a_symptom_and_no_counts(self):
        ready_but_silent = web(answers=False)
        scaled_to_zero = web(answers=False, want=0, ready=0)
        results = [build(source(cluster(w)), source(COOL), source([]), NOW)
                   for w in (ready_but_silent, scaled_to_zero)]
        found = [self.item(r, "deployment/sandbox/web") for r in results]
        self.assertEqual(found[0]["state"], "down")
        self.assertEqual(found[0], found[1])  # two causes, one identical symptom

    def test_prometheus_down_marks_readings_unknown_and_keeps_the_rest(self):
        r = build(source(cluster()), source(HOT, ok=False, age=300), source([]), NOW)
        node = self.item(r, "node/pi-node1")
        self.assertEqual(node["state"], "up")
        self.assertEqual(node["readings"], {"state": "unknown", "temp_c": 90.0, "disk_pct": 20.0, "age_seconds": 300})
        self.assertEqual(r["status"], "unknown")

    def test_kubernetes_down_is_unknown_not_gone(self):
        r = build(source(cluster(web()), ok=False, age=60), source(COOL), source([]), NOW)
        self.assertEqual({i["state"] for i in r["items"]}, {"unknown"})

    def test_down_monitors_are_problems(self):
        r = build(source(cluster()), source(COOL), source([{"id": 7, "name": "gw", "status": 0}]), NOW)
        self.assertEqual((r["status"], r["problems"]), ("down", ["monitor/7"]))

    def test_result_is_json(self):
        json.dumps(jsonable_encoder(build(source(None, False, None), source(None, False, None),
                                          source(None, False, None), NOW)))


class SourceCache(unittest.TestCase):
    def test_failure_keeps_the_last_good_answer(self):
        replies = iter([{"a": 1}])
        s = overview.Source("test", lambda: next(replies))
        self.assertEqual(s.read()["value"], {"a": 1})
        s.next_try = 0.0  # pretend the cache expired; the second call raises
        again = s.read()
        self.assertEqual((again["ok"], again["value"]), (False, {"a": 1}))


if __name__ == "__main__":
    unittest.main()
```

### Run the tests on your PC

From the repo root, check your Python first:

```powershell
python --version
```

It needs 3.11 or newer. If the command is not found, or it opens the Microsoft Store, skip this and let the pull request run the tests. Run these one at a time, and stop if one shows an error:

```powershell
cd lab-api
python -m venv $env:TEMP\lab-api-venv
& $env:TEMP\lab-api-venv\Scripts\python.exe -m pip install -q -r requirements.txt
& $env:TEMP\lab-api-venv\Scripts\python.exe -m unittest discover -s tests -t .
cd ..
```

- **Predict before you write your function:** 61 tests, `errors=7`, all in `CronJobRules`.
- **Predict after:** 61 tests, `OK`. One line saying `source test failed: StopIteration` is expected, because a test breaks a source on purpose.

## 4. The Kubernetes files

**`k8s/map/map-rbac.yaml`**

<!-- file: k8s/map/map-rbac.yaml -->
```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: map
---
apiVersion: v1
kind: ServiceAccount
metadata:
  name: map-reader
  namespace: map
---
# Read-only, and only these three kinds. No Jobs, ConfigMaps or Secrets: the sandbox
# answers live in the first two.
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: map-reader
rules: []   # you write this, see step 4
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: map-reader
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: map-reader }
subjects:
  - { kind: ServiceAccount, name: map-reader, namespace: map }
```

### You write: the `rules`

The account needs to `list` exactly three things: nodes, deployments and cronjobs. Nothing else, and no other verb. Each one is in a different API group. Find the groups on node2:

```bash
kubectl api-resources | grep -E '^(nodes|deployments|cronjobs) '
```

The APIVERSION column shows `group/version`. When it shows only `v1`, the group is an empty string: `""`.

**`k8s/map/map-api.yaml`**

<!-- file: k8s/map/map-api.yaml -->
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: map-api
  namespace: map
spec:
  replicas: 1
  selector:
    matchLabels:
      app: map-api
  template:
    metadata:
      labels:
        app: map-api
    spec:
      serviceAccountName: map-reader   # map-rbac.yaml
      securityContext:
        runAsNonRoot: true
        runAsUser: 10001
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: map-api
          image: ghcr.io/wakethelight/lab-api:0.1.6
          imagePullPolicy: IfNotPresent
          command: ["uvicorn", "app.overview:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
          ports:
            - containerPort: 8080
          env:
            - name: PROMETHEUS_URL
              value: http://prometheus-server.monitoring.svc.cluster.local
            - name: KUMA_URL
              value: http://uptime-kuma.kuma.svc.cluster.local:3001
            - name: KUMA_SLUGS        # published status pages, same slugs Homepage uses
              value: lab,apps,gw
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
  name: map-api
  namespace: map
spec:
  selector:
    app: map-api
  ports:
    - port: 8080
      targetPort: 8080
```

**`k8s/map/kustomization.yaml`**

<!-- file: k8s/map/kustomization.yaml -->
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - map-rbac.yaml
  - map-api.yaml
```

**`k8s/map/apply.sh`**

<!-- file: k8s/map/apply.sh -->
```bash
#!/usr/bin/env bash
# Idempotent: safe to run as often as you like. No secrets needed.
set -euo pipefail
cd "$(dirname "$0")"
kubectl apply -k .
kubectl -n map rollout status deploy/map-api --timeout=180s
kubectl -n map get pod,svc
```

## 5. Version bump, then merge

Change `0.1.5` to `0.1.6` on one line in each of these six files. The new `map-api.yaml` already has it.

- `.github/workflows/lab-api.yml` (`VERSION`)
- `lab-api/app/main.py`
- `k8s/pulse/lab-api.yaml`
- `k8s/pulse/digest.yaml`
- `k8s/triage/cronjob.yaml`
- `k8s/ops/ops-api.yaml`

Leave `k8s/sandbox` on 0.1.2. Check, and expect no output:

```powershell
git grep -n "0\.1\.5" -- "*.yaml" "*.yml" "*.py"
```

Commit:

```powershell
git add docs/live-map/build-1-overview-api.md
git add docs/adr/0009-map-api.md
git add lab-api/app/overview_core.py
git add lab-api/app/overview.py
git add lab-api/app/main.py
git add lab-api/tests/test_overview.py
git add .github/workflows/lab-api.yml
git add k8s/map/map-rbac.yaml
git add k8s/map/map-api.yaml
git add k8s/map/kustomization.yaml
git add k8s/map/apply.sh
git add k8s/pulse/lab-api.yaml
git add k8s/pulse/digest.yaml
git add k8s/triage/cronjob.yaml
git add k8s/ops/ops-api.yaml
git status --short
git commit -m "Live map part 1: overview API (lab-api 0.1.6)"
git push -u origin lab/map-api
```

- **Predict:** on the pull request, `test` passes and `image` is skipped.
- Merge, then wait for `image` on main to go green. **Do not start step 6 before that**, or the pods sit in `ImagePullBackOff`.

## 6. Deploy (node2)

```bash
git pull
bash k8s/map/apply.sh
bash k8s/pulse/apply.sh
bash k8s/ops/apply.sh
bash k8s/triage/apply.sh
```

**Predict:** one `map-api` pod, 1/1 Running, and a ClusterIP Service on 8080.

Prove the account is as small as you meant it to be:

```bash
SA=system:serviceaccount:map:map-reader
for r in nodes deployments.apps cronjobs.batch jobs.batch configmaps secrets pods; do
  printf '%-18s %s\n' "$r" "$(kubectl auth can-i list "$r" -A --as=$SA 2>/dev/null)"
done
```

**Predict:** `yes` three times, then `no` four times.

## 7. Read it (node2)

`ov` and `brief` are shortcuts that last only for this terminal session. Paste them again after a new login.

```bash
ov() { kubectl get --raw /api/v1/namespaces/map/services/map-api:8080/proxy/api/v1/overview; }
brief() { ov | python3 -c '
import json, sys
d = json.load(sys.stdin)
print("status:", d["status"], "| problems:", d["problems"])
for k, v in d["sources"].items(): print(" ", k, v)
for i in d["items"]: print("  %-12s %-42s %s" % (i["state"], i["id"], i["detail"]))'; }
ov | python3 -m json.tool | less
brief
```

**Predict:**

- All three sources say `'ok': True`.
- Three nodes are `up`, and each has a temperature and disk value in the full output.
- `triage`, `scenario-run`, `scenario-reveal` and `scenario-reset` are `off`, because they are suspended.
- Any `warn` or `down` is either real or a rule that does not fit. Check with kubectl before you believe it, and tell me if the rule is wrong.

## 8. Break it on purpose (node2)

Wait 20 seconds after each change, because answers are cached for 15.

**A. A sandbox fault shows as a symptom only.**

```bash
kubectl -n sandbox create job --from=cronjob/scenario-run map-test-1
```

Wait for the Discord post, then run `brief`. **Predict:** `deployment/sandbox/web` is `down, not answering` or `warn, rollout not finished`, with no hint of the cause. Solve it as a normal drill, then run `brief` again and expect `up`.

**B. Prometheus stops.** Keep this under two minutes. Grafana or Kuma may post an alert, which is correct.

```bash
kubectl -n monitoring scale deploy prometheus-server --replicas=0
sleep 30; brief
ov | python3 -m json.tool | grep -A5 '"readings"'
kubectl -n monitoring scale deploy prometheus-server --replicas=1
```

**Predict:** it still answers. `prometheus` shows `'ok': False` with a growing age, the readings say `unknown` but keep the old numbers, the nodes stay `up`, and `prometheus-server` shows `off, scaled to 0`.

**C. A planned node is not a problem.**

```bash
kubectl cordon pi-node3; sleep 20; brief
kubectl uncordon pi-node3
```

**Predict:** `node/pi-node3` is `maintenance, cordoned`, and it is not in `problems`.

## Done when

- One command shows a sandbox fault as a symptom.
- With Prometheus stopped, it still answers and marks those values `unknown`.
- `map-reader` cannot list Jobs, ConfigMaps, Secrets or Pods.

Then tell me it is live. I will tick J8, update CLAUDE-CONTEXT.md and the design note, and write J9: the phone page.

## Answers

Try first. These are the versions the tests were run against.

<details>
<summary>cronjob_state</summary>

```python
    if suspended:
        return "off", "suspended"
    if last_schedule is None:
        return "off", "has not run yet"
    if last_success is not None and last_success >= last_schedule:
        return "up", "last run succeeded"
    if running and now - last_schedule < RUNNING_GRACE:
        return "up", "running now"
    return "warn", "last run did not succeed"
```

</details>

<details>
<summary>map-reader rules</summary>

```yaml
rules:
  - apiGroups: [""]
    resources: [nodes]
    verbs: [list]
  - apiGroups: [apps]
    resources: [deployments]
    verbs: [list]
  - apiGroups: [batch]
    resources: [cronjobs]
    verbs: [list]
```

</details>
