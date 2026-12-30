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
        "map_page.css", "map_page.js", "map_iso.css", "map_iso.js", "map_lines.js")}
PAGE_HEADERS = {
    "Cache-Control": "no-cache",  # after a release, the browser must not keep the old page
    "Content-Security-Policy": "default-src 'self'",  # run only our own files, no inline scripts
}


def page(request: Request) -> FileResponse:
    return FileResponse(PAGE_DIR / PAGE_FILES[request.url.path], headers=PAGE_HEADERS)


for path in PAGE_FILES:  # one list decides what is served, so a file can't be forgotten
    app.get(path)(page)