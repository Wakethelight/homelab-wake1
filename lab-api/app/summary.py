"""Pure logic: turn node and pod facts into a status summary and a Discord embed.

No Kubernetes imports here, so the tests run with the standard library only.
"""

from collections import Counter
from dataclasses import dataclass
from urllib.parse import urlencode, urlsplit, urlunsplit

GREEN = 0x2ECC71
AMBER = 0xF1C40F
RED = 0xE74C3C

FIELD_LIMIT = 1024  # Discord rejects an embed field value over 1024 characters
ATTENTION_SHOWN = 10
RESTARTS_SHOWN = 5
NAMESPACES_SHOWN = 20


@dataclass(frozen=True)
class Node:
    name: str
    ready: bool


@dataclass(frozen=True)
class Pod:
    namespace: str
    name: str
    phase: str
    waiting_reason: str | None = None  # e.g. CrashLoopBackOff, ImagePullBackOff
    restarts: int = 0  # sum of all container restart counts in this pod


def pod_unhealthy(pod: Pod) -> bool:
    """Succeeded = a finished Job pod (kubectl shows it as Completed). Running is fine
    unless a container is stuck waiting, which is how CrashLoopBackOff looks (phase is
    still Running)."""
    if pod.phase not in ("Running", "Succeeded"):
        return True
    return pod.waiting_reason is not None


def pod_state(pod: Pod) -> str:
    """The word kubectl would show: a stuck container's reason wins over the phase."""
    if pod.waiting_reason:
        return pod.waiting_reason
    if pod.phase == "Succeeded":
        return "Completed"
    return pod.phase


def summarize(nodes: list[Node], pods: list[Pod], expected: int) -> dict:
    ready = sum(1 for n in nodes if n.ready)
    bad_pods = [p for p in pods if pod_unhealthy(p)]
    bad = sorted(f"{p.namespace}/{p.name}" for p in bad_pods)
    status = "ok" if ready >= expected and not bad else "degraded"
    if ready < expected:
        severity = "critical"
    elif bad:
        severity = "warning"
    else:
        severity = "ok"

    namespaces: dict[str, dict[str, int]] = {}
    for p in pods:
        entry = namespaces.setdefault(p.namespace, {"total": 0, "unhealthy": 0})
        entry["total"] += 1
        if pod_unhealthy(p):
            entry["unhealthy"] += 1

    restarting = sorted(
        ({"pod": f"{p.namespace}/{p.name}", "restarts": p.restarts} for p in pods if p.restarts > 0),
        key=lambda d: (-d["restarts"], d["pod"]),
    )

    return {
        "status": status,
        "severity": severity,
        "restarts_total": sum(p.restarts for p in pods),
        "restarting": restarting,
        "restarts_by_pod": {f"{p.namespace}/{p.name}": p.restarts for p in pods if p.restarts > 0},
        "nodes_ready": ready,
        "nodes_expected": expected,
        "pods_total": len(pods),
        "pods_not_running": len(bad),
        "pod_states": dict(Counter(pod_state(p) for p in pods)),
        "namespaces": namespaces,
        "nodes": [{"name": n.name, "ready": n.ready} for n in sorted(nodes, key=lambda n: n.name)],
        "unhealthy_pods": bad,
        "unhealthy_detail": sorted(
            ({"pod": f"{p.namespace}/{p.name}", "state": pod_state(p)} for p in bad_pods),
            key=lambda d: d["pod"],
        ),
    }


def _clip(text: str, limit: int = FIELD_LIMIT) -> str:
    return text if len(text) <= limit else text[: limit - 1] + "…"


def _state_icon(state: str) -> str:
    if state == "Running":
        return "🟢"
    if state == "Completed":
        return "✅"
    if state in ("Pending", "ContainerCreating", "PodInitializing"):
        return "🟡"
    return "🔴"


def _ordered_states(states: dict[str, int]) -> list[str]:
    first = [s for s in ("Running", "Completed") if s in states]
    rest = sorted((s for s in states if s not in first), key=lambda s: (-states[s], s))
    return first + rest


def build_embed(summary: dict, dashboard_url: str, timestamp: str) -> dict:
    """One Discord embed. timestamp is an ISO 8601 string, passed in so tests are stable."""
    severity = summary["severity"]
    title = {
        "ok": "Lab digest: all clear",
        "warning": "Lab digest: pods need attention",
        "critical": "Lab digest: node problem",
    }[severity]
    color = {"ok": GREEN, "warning": AMBER, "critical": RED}[severity]

    description = (
        f"**{summary['nodes_ready']}/{summary['nodes_expected']}** nodes Ready"
        f" · **{summary['pods_total']}** pods"
        f" · **{summary['pods_not_running']}** unhealthy"
    )
    if dashboard_url:
        description += f"\n[Open dashboard]({dashboard_url})"

    node_lines = [f"{'🟢' if n['ready'] else '🔴'} {n['name']}" for n in summary["nodes"]]
    missing = summary["nodes_expected"] - len(summary["nodes"])
    if missing > 0:
        node_lines.append(f"⚫ {missing} missing")

    states = summary["pod_states"]
    state_lines = [f"{_state_icon(s)} {s}: {states[s]}" for s in _ordered_states(states)]

    namespaces = summary["namespaces"]
    ordered = sorted(namespaces, key=lambda ns: (namespaces[ns]["unhealthy"] == 0, ns))
    ns_lines = []
    for ns in ordered[:NAMESPACES_SHOWN]:
        entry = namespaces[ns]
        healthy = entry["total"] - entry["unhealthy"]
        flag = "  !" if entry["unhealthy"] else ""
        ns_lines.append(f"{ns[:24]:<24} {healthy}/{entry['total']}{flag}")
    if len(ordered) > NAMESPACES_SHOWN:
        ns_lines.append(f"(+{len(ordered) - NAMESPACES_SHOWN} more)")

    fields = [
        {"name": "Nodes", "value": _clip("\n".join(node_lines) or "none"), "inline": True},
        {"name": "Pod states", "value": _clip("\n".join(state_lines) or "no pods"), "inline": True},
        {
            "name": "Healthy / total by namespace",
            "value": _clip("```\n" + ("\n".join(ns_lines) or "none") + "\n```"),
            "inline": False,
        },
    ]

    detail = summary["unhealthy_detail"]
    if detail:
        shown = detail[:ATTENTION_SHOWN]
        by_pod = summary["restarts_by_pod"]
        lines = []
        for d in shown:
            restarts = by_pod.get(d["pod"], 0)
            suffix = f" · {restarts} restarts" if restarts else ""
            lines.append(f"🔴 `{d['pod']}` {d['state']}{suffix}")
        if len(detail) > len(shown):
            lines.append(f"(+{len(detail) - len(shown)} more)")
        fields.append({"name": "Needs attention", "value": _clip("\n".join(lines)), "inline": False})

    restarting = summary["restarting"]
    if restarting:
        shown = restarting[:RESTARTS_SHOWN]
        lines = [f"🔁 `{d['pod']}` {d['restarts']}" for d in shown]
        if len(restarting) > len(shown):
            lines.append(f"(+{len(restarting) - len(shown)} more)")
        fields.append(
            {
                "name": f"Restarts ({summary['restarts_total']} total)",
                "value": _clip("\n".join(lines)),
                "inline": False,
            }
        )

    embed = {
        "title": title,
        "description": description,
        "color": color,
        "fields": fields,
        "footer": {"text": f"lab-digest · expecting {summary['nodes_expected']} nodes"},
        "timestamp": timestamp,
    }
    if dashboard_url:
        embed["url"] = dashboard_url
    return embed


def kuma_push_url(base: str, status: str, msg: str) -> str:
    """Rebuild a Kuma Push URL with our own status and msg, dropping whatever query
    the stored URL carried (Kuma shows it as ?status=up&msg=OK&ping=)."""
    parts = urlsplit(base)
    query = urlencode({"status": status, "msg": msg})
    return urlunsplit((parts.scheme, parts.netloc, parts.path, query, ""))