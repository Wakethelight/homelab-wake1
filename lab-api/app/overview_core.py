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