"""Pure logic: turn node and pod facts into a status summary and a Discord message.

No Kubernetes imports here, so the tests run with the standard library only.
"""

from dataclasses import dataclass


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


def pod_unhealthy(pod: Pod) -> bool:
    """Succeeded = a finished Job pod (kubectl shows it as Completed). Running is fine
    unless a container is stuck waiting, which is how CrashLoopBackOff looks (phase is
    still Running)."""
    if pod.phase not in ("Running", "Succeeded"):
        return True
    return pod.waiting_reason is not None


def summarize(nodes: list[Node], pods: list[Pod], expected: int) -> dict:
    ready = sum(1 for n in nodes if n.ready)
    bad = sorted(f"{p.namespace}/{p.name}" for p in pods if pod_unhealthy(p))
    status = "ok" if ready >= expected and not bad else "degraded"
    return {
        "status": status,
        "nodes_ready": ready,
        "nodes_expected": expected,
        "pods_not_running": len(bad),
        "nodes": [{"name": n.name, "ready": n.ready} for n in sorted(nodes, key=lambda n: n.name)],
        "unhealthy_pods": bad,
    }


def format_digest(summary: dict, dashboard_url: str) -> str:
    lines = [f"Lab digest: {summary['nodes_ready']} of {summary['nodes_expected']} nodes Ready"]
    for n in summary["nodes"]:
        lines.append(f"{n['name']}  {'Ready' if n['ready'] else 'NotReady'}")
    lines.append(f"Pods not Running: {summary['pods_not_running']}")
    if summary["unhealthy_pods"]:
        shown = summary["unhealthy_pods"][:10]
        more = len(summary["unhealthy_pods"]) - len(shown)
        tail = f" (+{more} more)" if more else ""
        lines.append("Unhealthy: " + ", ".join(shown) + tail)
    lines.append(f"Dashboard: {dashboard_url}")
    return "\n".join(lines)
