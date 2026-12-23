"""Lab ops console: a status board plus a short allowlist of actions, for the phone.

Runs from the lab-api image as its own Deployment (k8s/ops) with its own ServiceAccount.
Identity comes from a header that the Tailscale Ingress proxy sets. That header is only
trustworthy because k8s/ops/netpol.yaml lets nothing else in the cluster reach this pod.
"""

import json
import os
from datetime import UTC, datetime
from pathlib import Path
from typing import Annotated

from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import HTMLResponse

TIMEOUT_SECONDS = 10

#"read the ops.html that sits next to this Python file"
PAGE = (Path(__file__).parent / "ops.html").read_text(encoding="utf-8")

# The allowlist: name in the URL -> (namespace, deployment). Adding a line here does nothing
# until k8s/ops/ops-rbac.yaml grants the same deployment. Both have to agree.
SERVICES = {
    "homepage": ("homepage", "homepage"),
    "kuma": ("kuma", "uptime-kuma"),
    "sandbox-web": ("sandbox", "web"),
}

app = FastAPI(title="Lab ops", docs_url=None, redoc_url=None, openapi_url=None)


def allowed_users() -> set[str]:
    # Empty or missing means nobody gets in.
    raw = os.environ.get("OPS_ALLOWED_USERS", "")
    return {u.strip().lower() for u in raw.split(",") if u.strip()}


def audit(user: str, action: str, target: str, result: str) -> None:
    now = datetime.now(UTC).isoformat(timespec="seconds")
    print(json.dumps({"audit": True, "ts": now, "user": user, "action": action,
                      "target": target, "result": result}), flush=True)


def caller(request: Request, tailscale_user_login: Annotated[str | None, Header()] = None) -> str:
    user = (tailscale_user_login or "").strip().lower()
    if user not in allowed_users():
        audit(user or "none", request.method, request.url.path, "denied")
        raise HTTPException(403, f"not allowed: {user or 'no Tailscale identity'}")
    return user


Caller = Annotated[str, Depends(caller)]


def apis():
    # Built per call, so importing this module never needs a cluster.
    from kubernetes import client, config

    try:
        config.load_incluster_config()
    except config.ConfigException:
        config.load_kube_config()
    return client.CoreV1Api(), client.AppsV1Api()


@app.get("/healthz")
def healthz() -> dict:
    return {"ok": True}


def service_status(apps, name: str) -> dict:
    namespace, deployment = SERVICES[name]
    try:
        d = apps.read_namespaced_deployment(deployment, namespace, _request_timeout=TIMEOUT_SECONDS)
    except Exception as exc:  # one unreadable service must not hide the others
        reason = "no access" if getattr(exc, "status", None) == 403 else "unknown"
        return {"name": name, "ready": 0, "want": 0, "settled": False, "problem": reason}
    want = d.spec.replicas or 0
    settled = (
        (d.status.observed_generation or 0) >= d.metadata.generation
        and (d.status.updated_replicas or 0) == want
        and (d.status.replicas or 0) == want
        and (d.status.available_replicas or 0) == want
    )
    return {"name": name, "ready": d.status.ready_replicas or 0, "want": want,
            "settled": settled, "problem": None}


@app.get("/status")
def status(user: Caller) -> dict:
    try:
        core, apps = apis()
        nodes = [
            {"name": n.metadata.name,
             "ready": any(c.type == "Ready" and c.status == "True" for c in n.status.conditions or []),
             "cordoned": bool(n.spec.unschedulable)}
            for n in core.list_node(_request_timeout=TIMEOUT_SECONDS).items
        ]
    except Exception as exc:
        raise HTTPException(503, f"cluster unreachable: {type(exc).__name__}")
    services = [service_status(apps, name) for name in SERVICES]
    return {"user": user, "nodes": sorted(nodes, key=lambda n: n["name"]), "services": services}


@app.post("/redeploy/{service}")
def redeploy(service: str, user: Caller, x_ops_action: Annotated[str | None, Header()] = None) -> dict:
    # Another website open on the phone could make the browser POST here, and Tailscale would
    # add a valid identity. A custom header stops that: browsers will not send one cross-site
    # without permission, which this app never gives.
    if x_ops_action != "redeploy":
        audit(user, "redeploy", service, "denied: missing header")
        raise HTTPException(403, "missing X-Ops-Action header")
    if service not in SERVICES:
        audit(user, "redeploy", service, "denied: not in allowlist")
        raise HTTPException(404, "not in the allowlist")
    namespace, deployment = SERVICES[service]
    stamp = datetime.now(UTC).isoformat(timespec="seconds")
    # The same change `kubectl rollout restart` makes.
    body = {"spec": {"template": {"metadata": {"annotations": {
        "kubectl.kubernetes.io/restartedAt": stamp}}}}}
    try:
        _core, apps = apis()
        apps.patch_namespaced_deployment(deployment, namespace, body, _request_timeout=TIMEOUT_SECONDS)
    except Exception as exc:
        audit(user, "redeploy", service, f"failed: {type(exc).__name__} {getattr(exc, 'status', '')}".strip())
        raise HTTPException(502, "the cluster refused or did not answer, see the audit log")
    audit(user, "redeploy", service, "ok")
    return {"ok": True, "restarted_at": stamp}


@app.get("/", response_class=HTMLResponse)
def index(user: Caller) -> str:
    return PAGE
