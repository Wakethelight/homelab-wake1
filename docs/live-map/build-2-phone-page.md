# Live map, part 2: the list page (OVERFLOW J9)

One page at `https://maps.tail1e129f.ts.net` that shows what part 1 collects: problems first, then nodes, apps, jobs, Kuma checks and data sources. It refreshes every 30 seconds and says so when it loses contact.

- **Time:** about two 1-hour sessions. Session 1 is steps 1 to 5 (code, merged). Session 2 is steps 6 to 9 (cluster and browser).
- **Cost:** free.
- **You write two pieces:** one Python function (step 2) and one Ingress (step 4). Both are fill-in-the-blank, with answers at the bottom.
- **Tested before you got it:** all 69 tests with your pinned packages, and the page at computer and phone size when healthy, with three problems, and after losing contact. **Not tested:** your real cluster.

## Design

| Option | Good | Bad |
|---|---|---|
| A. Python builds the finished HTML | No JavaScript | The browser has to reload the whole page, and it can't tell you that it lost contact |
| B. Plain HTML, CSS and JavaScript files that read the API | No build step, and part 3 (the map) can reuse the same data and files | A little JavaScript to look after |
| C. A framework such as React | Nice for big apps | A build step and many packages, for one page |

I recommend **B**. It needs no new ADR. Add a line to 0009 if you like.

**No login, on purpose.** Anyone on your tailnet can see it, and it only shows names and states. That is why it stays read-only. Buttons belong in the ops console.

## 1. Branch (PC)

From the repo folder, start from the current `main`:

```powershell
git switch main
git pull
git switch -c lab/map-list-page
```

**Expect:** `Switched to a new branch 'lab/map-list-page'`.

## 2. The Python (three small edits and one function)

### Edit A: `lab-api/app/overview_core.py`, a new function

Paste this directly above the line `def _item(`:

```python
def age_text(seconds: int | None) -> str:
    """How long ago, in short words: "42 s ago", "5 min ago", "3 h ago"."""
    if seconds is None:
        return ____
    if seconds < 60:
        return f"{seconds} s ago"
    if seconds < ____:
        return f"{seconds // 60} min ago"
    if seconds < 86400:
        return f"{seconds // ____} h ago"
    return f"{seconds // 86400} d ago"
```

**You write: the three blanks.** It works like `cronjob_state`: the first match wins. Two new things:

- `f"{seconds} s ago"` puts the value into the text. With `seconds = 42` it becomes `42 s ago`.
- `//` divides and drops the remainder. `125 // 60` is `2`, so 125 seconds is `2 min ago`.

| Blank | Question |
|---|---|
| 1 | What should it say when there was never an answer? One word, in quotes |
| 2 | How many seconds are in an hour? Below that, minutes read better |
| 3 | What do you divide seconds by to get hours? |

**Check it by hand:** what does `age_text(7300)` return?

### Edit B: same file, the CronJob line

Find this line inside `build`:

```python
        items.append(_item("cronjob", c["name"], c["namespace"], state, last_success=c["last_success"]))
```

Replace it with:

```python
        age = None if c["last_success"] is None else int((now - c["last_success"]).total_seconds())
        items.append(_item("cronjob", c["name"], c["namespace"], state,
                           last_success=c["last_success"], last_success_ago=age_text(age)))
```

### Edit C: same file, the sources line near the end

Find:

```python
        "sources": {k: {"ok": s["ok"], "age_seconds": s["age_seconds"]} for k, s in sources.items()},
```

Replace it with:

```python
        "sources": {k: {"ok": s["ok"], "age_seconds": s["age_seconds"], "last_seen": age_text(s["age_seconds"])}
                    for k, s in sources.items()},
```

### `lab-api/app/overview.py`: replace the whole file

It gains the page route at the bottom and three imports.

File: `lab-api/app/overview.py`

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

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse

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


# The page: plain files next to this one, in map_page/. Only these three paths are served.
PAGE_DIR = Path(__file__).parent / "map_page"
PAGE_FILES = {"/": "map_page.html", "/map_page.css": "map_page.css", "/map_page.js": "map_page.js"}
PAGE_HEADERS = {
    "Cache-Control": "no-cache",  # after a release, the browser must not keep the old page
    "Content-Security-Policy": "default-src 'self'",  # run only our own files, no inline scripts
}


@app.get("/")
@app.get("/map_page.css")
@app.get("/map_page.js")
def page(request: Request) -> FileResponse:
    return FileResponse(PAGE_DIR / PAGE_FILES[request.url.path], headers=PAGE_HEADERS)
```

## 3. The page

Make a new folder `lab-api/app/map_page/` with three files. HTML is the structure, CSS is the look, JavaScript fills in the data.

File: `lab-api/app/map_page/map_page.html`

```html
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#13122b">
  <title>Wake Lab</title>
  <link rel="stylesheet" href="/map_page.css">
  <script src="/map_page.js" defer></script>
</head>
<body>
  <header>
    <h1>Wake Lab</h1>
    <p id="headline" role="status">Loading</p>
    <p id="updated"></p>
  </header>

  <section id="problems-box" hidden>
    <h2>Problems</h2>
    <ul id="problems"></ul>
  </section>

  <!-- One block per group. map_page.js fills each list and its count, and never touches open/closed. -->
  <details open><summary>Nodes <span id="nodes-count"></span></summary><ul id="nodes"></ul></details>
  <details><summary>Apps <span id="apps-count"></span></summary><ul id="apps"></ul></details>
  <details><summary>Jobs <span id="jobs-count"></span></summary><ul id="jobs"></ul></details>
  <details><summary>Kuma checks <span id="checks-count"></span></summary><ul id="checks"></ul></details>
  <details open><summary>Data sources <span id="sources-count"></span></summary><ul id="sources"></ul></details>
</body>
</html>
```

File: `lab-api/app/map_page/map_page.css`

```css
/* Midnight colors, from docs/live-map/design.md */
:root {
  --bg: #13122b;
  --panel: #1e1c40;
  --text: #ebe9fb;
  --muted: #b6b2dc;
  --home: #c0aaff;
  --down: #ff8f7a;
  --warn: #ffd76a;
  --maintenance: #74e0f2;
}

body {
  margin: 0 auto;
  max-width: 1200px;
  padding: 20px 16px 40px;
  background: var(--bg);
  color: var(--text);
  font: 17px/1.45 system-ui, sans-serif;
}

h1 { margin: 0; font-size: 22px; }
h2 { margin: 24px 0 8px; font-size: 17px; }
p { margin: 4px 0; }
ul { margin: 0; padding: 0; list-style: none; }

#headline { font-size: 20px; }
#updated { color: var(--muted); font-size: 15px; }

summary { margin-top: 12px; padding: 12px 0; min-height: 20px; cursor: pointer; font-weight: 600; }
summary span { color: var(--muted); font-weight: 400; }

li {
  display: flex;
  justify-content: space-between;
  gap: 16px;
  margin: 6px 0;
  padding: 10px 14px;
  border-left: 4px solid var(--home);
  border-radius: 6px;
  background: var(--panel);
}
li .name { min-width: 0; overflow-wrap: anywhere; }
li .name small { display: block; color: var(--muted); font-size: 14px; }
li .detail { max-width: 55%; text-align: right; }

/* The state is always written in words too, so color is never the only signal. */
.down { border-color: var(--down); }
.down .detail, #headline.down { color: var(--down); }
.warn { border-color: var(--warn); }
.warn .detail, #headline.warn, #headline.unknown { color: var(--warn); }
.maintenance { border-color: var(--maintenance); }
.off, .unknown { border-color: var(--muted); border-left-style: dashed; }
.off .detail, .unknown .detail { color: var(--muted); }

/* The page itself lost contact: everything below the header is old. */
body.stale section, body.stale details { opacity: 0.5; }
body.stale #updated { color: var(--warn); }

/* Computer: use the width. Lists become two or three columns. */
@media (min-width: 800px) {
  body { padding: 32px 32px 48px; }
  ul { display: grid; grid-template-columns: repeat(auto-fill, minmax(340px, 1fr)); gap: 8px; }
  li { margin: 0; }
}
```

File: `lab-api/app/map_page/map_page.js`

```javascript
"use strict";
// Draws /api/v1/overview as a list. Read-only: it only ever sends GET.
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
  return row(item.name, item.namespace, item.state, item.detail);
}

const checkRow = (check) => row(check.name, "Kuma check", check.state, check.state);

function fill(id, things, toRow) {
  const count = {};
  for (const t of things) count[t.state] = (count[t.state] || 0) + 1;
  $(id).replaceChildren(...things.map(toRow));
  $(`${id}-count`).textContent = Object.entries(count).map(([state, n]) => `${n} ${state}`).join(", ");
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

  const sources = Object.entries(data.sources).map(([name, s]) => ({ name, state: s.ok ? "up" : "unknown", ...s }));
  fill("sources", sources, (s) => row(s.name, "", s.state, s.ok ? "answering" : `silent, last seen ${s.last_seen}`));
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

refresh();
setInterval(refresh, REFRESH_MS);
setInterval(showAge, 1000);
// Browsers slow timers down in background tabs, so refresh at once when the page is opened again.
document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });
```

Two ideas worth knowing here:

- **`textContent`, never `innerHTML`.** A Kuma monitor named `<b>x</b>` shows up as those characters and is never run as code. A test checks this.
- **The page is honest about itself.** Part 1 says when a source is silent. `showAge` does the same for the page when your browser loses the lab.

### The tests

File: `lab-api/tests/test_map_page.py`

```python
"""The page files and the "last seen" text. No cluster and no browser needed."""

import re
import unittest
from types import SimpleNamespace

from app import overview
from app.overview_core import age_text


class AgeText(unittest.TestCase):
    def test_never(self):
        self.assertEqual(age_text(None), "never")

    def test_seconds(self):
        self.assertEqual(age_text(0), "0 s ago")
        self.assertEqual(age_text(59), "59 s ago")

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
            self.assertIn(link, overview.PAGE_FILES)

    def test_page_only_reads_and_never_builds_html_from_data(self):
        script = (overview.PAGE_DIR / "map_page.js").read_text(encoding="utf-8")
        for word in ("innerHTML", "insertAdjacentHTML", "POST"):
            self.assertNotIn(word, script)


if __name__ == "__main__":
    unittest.main()
```

Your function's tests are in `AgeText`. The pull request runs them, or save your files and ask me to run them first.

## 4. The Kubernetes files

### You write: `k8s/map/ingress-ts.yaml`

Your ops console already has one. Same shape, four blanks:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: map-ts
  namespace: ____          # 1. where does map-api live?
spec:
  ingressClassName: ____   # 2. look in k8s/ops/ingress-ts.yaml
  defaultBackend:
    service:
      name: ____           # 3. the Service at the bottom of k8s/map/map-api.yaml
      port:
        number: 8080
  tls:
    - hosts:
        - ____             # 4. the first word of the address you want
```

### `k8s/map/kustomization.yaml`: replace the whole file

File: `k8s/map/kustomization.yaml`

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - map-rbac.yaml
  - map-api.yaml
  - ingress-ts.yaml
```

## 5. Version bump, then merge (PC)

Change `0.1.6` to `0.1.7` on one line in each of these seven files:

- `.github/workflows/lab-api.yml` (`VERSION`)
- `lab-api/app/main.py`
- `k8s/pulse/lab-api.yaml`
- `k8s/pulse/digest.yaml`
- `k8s/triage/cronjob.yaml`
- `k8s/ops/ops-api.yaml`
- `k8s/map/map-api.yaml`

Check, and expect no output from either line:

```powershell
git grep -n "0\.1\.6" -- "*.yaml" "*.yml" "*.py"
Select-String -Path lab-api\app\overview_core.py, k8s\map\ingress-ts.yaml -Pattern "____"
```

Commit:

```powershell
git add lab-api/app/overview_core.py
git add lab-api/app/overview.py
git add lab-api/app/main.py
git add lab-api/app/map_page/map_page.html
git add lab-api/app/map_page/map_page.css
git add lab-api/app/map_page/map_page.js
git add lab-api/tests/test_map_page.py
git add .github/workflows/lab-api.yml
git add k8s/map/ingress-ts.yaml
git add k8s/map/kustomization.yaml
git add k8s/map/map-api.yaml
git add k8s/pulse/lab-api.yaml
git add k8s/pulse/digest.yaml
git add k8s/triage/cronjob.yaml
git add k8s/ops/ops-api.yaml
git status --short
git commit -m "Live map part 2: list page (lab-api 0.1.7)"
git push -u origin lab/map-list-page
```

- **Predict:** on the pull request, `test` passes and `image` is skipped.
- Merge, then wait for `image` on main to go green before step 6.

## 6. Deploy (node2)

```bash
git pull
bash k8s/map/apply.sh
bash k8s/pulse/apply.sh
bash k8s/ops/apply.sh
bash k8s/triage/apply.sh
kubectl -n map get ingress
```

**Predict:** `map-ts` has the address `map.tail1e129f.ts.net`. It can take a minute to appear.

## 7. Open it

With Tailscale on, open `https://map.tail1e129f.ts.net` in your browser. The first load can be slow while the certificate is issued.

**Predict:**

- "Everything is up", then "Updated N s ago" counting up and resetting about every 30 seconds.
- Three nodes with a temperature and disk use. Apps, Jobs and Kuma checks open when you click them.
- Three data sources, all answering.

It also fits a phone, if you ever want it there.

## 8. Break it on purpose

**A. The page loses the lab.** Leave the page open and run this on node2:

```bash
kubectl -n map scale deploy map-api --replicas=0
```

**Predict:** for a little over a minute, nothing changes but the counter. Then the list fades and it says "Lost contact with the lab". Bring it back, and it recovers within 30 seconds without a reload:

```bash
kubectl -n map scale deploy map-api --replicas=1
```

**B. A drained node (the "done when").** See what lives on node3 first, then drain it:

```bash
kubectl get pods -A -o wide --field-selector spec.nodeName=pi-node3
kubectl drain pi-node3 --ignore-daemonsets --delete-emptydir-data --timeout=180s
```

**Predict, before you look at the page:** which apps from that list will move to another node, and which can't?

- `pi-node3` turns to `cordoned` within a minute, and it is not counted as a problem.
- An app whose volume is on node3 shows `0 of 1 ready` and **is** a problem. Its data can't move, so its pod waits for the node.
- If the map's own pod or its Tailscale proxy was on node3, the page drops out for a moment. That is test A for real.

Undo it within 10 minutes, so the Healthchecks.io alarm stays quiet:

```bash
kubectl uncordon pi-node3
```

This is what a node update will look like (OVERFLOW B18), so note which apps went down.

## 9. Link it from Homepage (PC)

In `k8s/homepage/config/services.yaml`, add this under `- Cluster:`, below the Ops card:

```yaml
    - Live Map:
        icon: mdi-map
        href: https://map.tail1e129f.ts.net
        description: The whole lab on one page
        siteMonitor: http://map-api.map.svc:8080/healthz
        widget:
          type: customapi
          url: http://map-api.map.svc:8080/api/v1/overview
          refreshInterval: 30000
          mappings:
            - field: status
              label: Status
              format: text
            - field: problems
              label: Problems
              format: size
```

```powershell
git add k8s/homepage/config/services.yaml
git commit -m "Link the live map from Homepage"
git push
```

That goes through a pull request like the rest, or on the same branch if you have not merged yet. Then run `git pull` and `bash k8s/homepage/apply.sh` on node2.

**Predict:** the card shows `up` and `0`.

## Done when

- The page loads in your browser over Tailscale.
- A drained node shows up within a minute.
- With the API stopped, the page says it lost contact and never shows old data as current.

Then tell me it is live. Next is J10, the isometric map, which draws this same data.

## Answers

<details>
<summary>age_text</summary>

- Blank 1: `"never"`
- Blank 2: `3600`
- Blank 3: `3600`
- `age_text(7300)` is `2 h ago`, because `7300 // 3600` is 2.

</details>

<details>
<summary>ingress-ts.yaml</summary>

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: map-ts
  namespace: map
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: map-api
      port:
        number: 8080
  tls:
    - hosts:
        - map
```

</details>
