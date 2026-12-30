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