"""Triage agent v0. Run as:  python -m app.triage

Reads one namespace (read-only), redacts it, asks a model in Azure, posts the answer.

Environment:
  TRIAGE_NAMESPACE   the namespace to look at (default sandbox)
  MODE               evidence = print what would be sent, call nothing outside the cluster
                     print    = ask the model, print the answer, do not post
                     post     = ask the model and post to Discord (default)
  IGNORE_PREFIXES    pods to skip, comma separated (default scenario-)
  AZURE_TENANT_ID, AZURE_CLIENT_ID, AZURE_CLIENT_SECRET   the agent's Entra identity
  MODEL_ENDPOINT     https://<name>.openai.azure.com
  MODEL_DEPLOYMENT   deployment name (default triage)
  URL                Discord webhook URL
"""

import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from app import triage_core as core

TIMEOUT_SECONDS = 10
MODEL_TIMEOUT_SECONDS = 90
LOG_LINES = 30
LOG_CHARS = 2000
EVENTS_KEPT = 25
USER_AGENT = "lab-triage/0.1 (homelab-wake1)"  # Discord rejects the default Python one
LOGIN_HOST = os.environ.get("LOGIN_HOST", "https://login.microsoftonline.com")
TOKEN_SCOPE = os.environ.get("TOKEN_SCOPE", "https://cognitiveservices.azure.com/.default")


# ---- Evidence: read-only, and only the fields a diagnosis needs --------------------------------
# Left out on purpose: environment values, annotations, ConfigMaps and Secrets.


def _selector_labels(labels: dict | None) -> dict:
    return {k: v for k, v in (labels or {}).items() if k != "scenario"}


def _port(value) -> str:
    return str(value) if value is not None else ""


def _container(c) -> dict:
    probes = {}
    for name in ("readiness_probe", "liveness_probe", "startup_probe"):
        probe = getattr(c, name)
        if probe and probe.http_get:
            probes[name] = f"GET {probe.http_get.path} port {_port(probe.http_get.port)}"
    resources = c.resources
    return {
        "name": c.name,
        "image": c.image,
        "ports": [{"name": p.name, "port": p.container_port} for p in c.ports or []],
        "probes": probes,
        "requests": dict((resources.requests if resources else None) or {}),
        "limits": dict((resources.limits if resources else None) or {}),
    }


def _volumes(spec) -> list[dict]:
    out = []
    for v in spec.volumes or []:
        if v.config_map:
            out.append({"volume": v.name, "configMap": v.config_map.name})
        elif v.secret:
            out.append({"volume": v.name, "secret": v.secret.secret_name})
        elif v.persistent_volume_claim:
            out.append({"volume": v.name, "pvc": v.persistent_volume_claim.claim_name})
    return out


def _conditions(items) -> list[dict]:
    return [
        {"type": c.type, "status": c.status, "reason": c.reason, "message": c.message} for c in items or []
    ]


def _state(state) -> dict:
    if state and state.waiting:
        return {"waiting": state.waiting.reason, "message": state.waiting.message}
    if state and state.terminated:
        return {"terminated": state.terminated.reason, "exit_code": state.terminated.exit_code}
    return {"running": True} if state and state.running else {}


def _logs(v1, namespace: str, pod: str, container: str, previous: bool) -> str:
    from kubernetes.client.exceptions import ApiException

    try:
        raw = v1.read_namespaced_pod_log(
            pod,
            namespace,
            container=container,
            previous=previous,
            tail_lines=LOG_LINES,
            _preload_content=False,
            _request_timeout=TIMEOUT_SECONDS,
        )
        return raw.data.decode("utf-8", "replace")[-LOG_CHARS:]
    except ApiException as err:  # normal for a container that never started
        return f"[no logs: HTTP {err.status}]"


def collect(namespace: str, ignore: tuple[str, ...]) -> dict:
    from kubernetes import client, config

    try:
        config.load_incluster_config()
    except config.ConfigException:
        config.load_kube_config()

    v1, apps = client.CoreV1Api(), client.AppsV1Api()
    discovery, net = client.DiscoveryV1Api(), client.NetworkingV1Api()
    kw = {"_request_timeout": TIMEOUT_SECONDS}

    deployments = []
    for d in apps.list_namespaced_deployment(namespace, **kw).items:
        s = d.status
        deployments.append(
            {
                "name": d.metadata.name,
                "replicas": {
                    "wanted": d.spec.replicas,
                    "current": s.replicas or 0,
                    "updated": s.updated_replicas or 0,
                    "ready": s.ready_replicas or 0,
                },
                "selector": d.spec.selector.match_labels or {},
                "containers": [_container(c) for c in d.spec.template.spec.containers],
                "volumes": _volumes(d.spec.template.spec),
                "conditions": _conditions(s.conditions),
            }
        )

    pods = []
    for p in v1.list_namespaced_pod(namespace, **kw).items:
        if p.metadata.name.startswith(ignore):
            continue
        containers, unwell = [], p.status.phase not in ("Running", "Succeeded")
        for cs in p.status.container_statuses or []:
            entry = {
                "name": cs.name,
                "image": cs.image,
                "ready": cs.ready,
                "restarts": cs.restart_count,
                "state": _state(cs.state),
                "last_state": _state(cs.last_state),
            }
            if not cs.ready or cs.restart_count:
                unwell = True
                entry["log"] = _logs(v1, namespace, p.metadata.name, cs.name, previous=False)
                if cs.restart_count:
                    entry["log_before_restart"] = _logs(v1, namespace, p.metadata.name, cs.name, previous=True)
            containers.append(entry)
        pod = {
            "name": p.metadata.name,
            "phase": p.status.phase,
            "labels": _selector_labels(p.metadata.labels),
            "containers": containers,
        }
        if unwell:
            pod["conditions"] = _conditions(p.status.conditions)
        pods.append(pod)

    services = [
        {
            "name": s.metadata.name,
            "selector": s.spec.selector or {},
            "ports": [{"port": x.port, "targetPort": _port(x.target_port)} for x in s.spec.ports or []],
        }
        for s in v1.list_namespaced_service(namespace, **kw).items
    ]

    endpoints = [
        {
            "service": (e.metadata.labels or {}).get("kubernetes.io/service-name"),
            "ports": [x.port for x in e.ports or []],
            "ready": sum(1 for x in e.endpoints or [] if x.conditions and x.conditions.ready),
            "total": len(e.endpoints or []),
        }
        for e in discovery.list_namespaced_endpoint_slice(namespace, **kw).items
    ]

    policies = [
        {
            "name": n.metadata.name,
            "selects": (n.spec.pod_selector.match_labels if n.spec.pod_selector else None) or {},
            "types": n.spec.policy_types or [],
            "ingress_rules": len(n.spec.ingress or []),
            "egress_rules": len(n.spec.egress or []),
        }
        for n in net.list_namespaced_network_policy(namespace, **kw).items
    ]

    events = [
        e
        for e in v1.list_namespaced_event(namespace, **kw).items
        if not (e.involved_object.name or "").startswith(ignore)
    ]
    events.sort(key=lambda e: str(e.last_timestamp or e.event_time or e.metadata.creation_timestamp))

    return {
        "namespace": namespace,
        "deployments": deployments,
        "pods": pods,
        "services": services,
        "endpoint_slices": endpoints,
        "network_policies": policies,
        "events_oldest_first": [
            {
                "type": e.type,
                "reason": e.reason,
                "object": f"{e.involved_object.kind}/{e.involved_object.name}",
                "message": e.message,
                "count": e.count or 1,
                "last_seen": str(e.last_timestamp or e.event_time or e.metadata.creation_timestamp),
            }
            for e in events[-EVENTS_KEPT:]
        ],
    }


# ---- Azure and Discord -------------------------------------------------------------------------


class CallFailed(Exception):
    """An outside call failed. The message is safe to print: it never holds a URL or a secret."""


def _post(what: str, url: str, body: bytes, headers: dict, timeout: int) -> bytes:
    request = urllib.request.Request(url, data=body, headers={"User-Agent": USER_AGENT, **headers}, method="POST")
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.read()
    except urllib.error.HTTPError as err:
        detail = ""
        if what != "discord":
            try:
                problem = json.loads(err.read())
                error = problem.get("error")
                detail = error.get("code") or "" if isinstance(error, dict) else str(error or "")
                codes = problem.get("error_codes")
                detail += f" AADSTS{codes[0]}" if codes else ""
            except (ValueError, AttributeError):
                pass
        raise CallFailed(f"{what} answered HTTP {err.code} {detail}".strip()) from None
    except OSError as err:
        raise CallFailed(f"{what} not reachable: {type(err).__name__}") from None


def get_token() -> str:
    """OAuth client credentials: prove who we are to Entra, get a token that lasts about an hour."""
    body = urllib.parse.urlencode(
        {
            "grant_type": "client_credentials",
            "client_id": os.environ["AZURE_CLIENT_ID"],
            "client_secret": os.environ["AZURE_CLIENT_SECRET"],
            "scope": TOKEN_SCOPE,
        }
    ).encode()
    url = f"{LOGIN_HOST}/{os.environ['AZURE_TENANT_ID']}/oauth2/v2.0/token"
    raw = _post("entra", url, body, {"Content-Type": "application/x-www-form-urlencoded"}, TIMEOUT_SECONDS)
    return json.loads(raw)["access_token"]


def ask_model(evidence: str) -> dict:
    body = json.dumps(core.build_request(os.environ.get("MODEL_DEPLOYMENT", "triage"), evidence)).encode()
    url = os.environ["MODEL_ENDPOINT"].rstrip("/") + "/openai/v1/responses"
    headers = {"Content-Type": "application/json", "Authorization": f"Bearer {get_token()}"}
    return json.loads(_post("model", url, body, headers, MODEL_TIMEOUT_SECONDS))


def post_discord(message: dict) -> None:
    _post("discord", os.environ["URL"], json.dumps(message).encode(), {"Content-Type": "application/json"}, 10)


def main() -> int:
    mode = os.environ.get("MODE", "post")
    if mode not in ("evidence", "print", "post"):
        print(f"unknown MODE {mode}", file=sys.stderr)
        return 2
    namespace = os.environ.get("TRIAGE_NAMESPACE", "sandbox")
    ignore = tuple(p for p in os.environ.get("IGNORE_PREFIXES", "scenario-").split(",") if p)

    try:
        evidence = core.evidence_text(collect(namespace, ignore))
        if mode == "evidence":
            print(evidence)
            print(f"[{len(evidence)} characters. Nothing was sent.]")
            return 0
        started = time.monotonic()
        response = ask_model(evidence)
        usage = core.usage_line(response, time.monotonic() - started)
        print(usage)
        answer = core.parse_answer(response)
    except Exception as err:
        known = isinstance(err, (CallFailed, core.BadAnswer))
        reason = str(err) if known else f"unexpected {type(err).__name__}"
        if isinstance(err, KeyError):  # an environment variable is not set; this is only its name
            reason = f"missing setting {err}. Run create-secrets.sh"
        status = getattr(err, "status", None)  # a Kubernetes ApiException carries the HTTP status
        reason += f" (HTTP {status})" if status else ""
        print(f"triage failed: {reason}", file=sys.stderr)
        if mode == "post":
            try:
                post_discord(core.build_failure(namespace, reason))
            except Exception:
                print("could not report the failure to Discord either", file=sys.stderr)
        return 1

    if mode == "print":
        print(json.dumps(answer, indent=2))
        return 0
    try:
        post_discord(core.build_message(namespace, answer, usage))
    except CallFailed as err:
        print(f"triage failed: {err}", file=sys.stderr)
        return 1
    print("posted to Discord")
    return 0


if __name__ == "__main__":
    sys.exit(main())
