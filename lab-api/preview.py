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