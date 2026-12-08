"""Read nodes and pods from the Kubernetes API using the pod's own ServiceAccount."""

from app.summary import Node, Pod

TIMEOUT_SECONDS = 10


def collect() -> tuple[list[Node], list[Pod]]:
    # Imported here so the unit tests (and anything else that only needs summary.py)
    # do not need the kubernetes package installed.
    from kubernetes import client, config

    try:
        config.load_incluster_config()  # inside a pod: token and CA from the mounted ServiceAccount
    except config.ConfigException:
        config.load_kube_config()  # on a dev machine: ~/.kube/config

    v1 = client.CoreV1Api()

    nodes = []
    for item in v1.list_node(_request_timeout=TIMEOUT_SECONDS).items:
        ready = any(c.type == "Ready" and c.status == "True" for c in (item.status.conditions or []))
        nodes.append(Node(name=item.metadata.name, ready=ready))

    pods = []
    for item in v1.list_pod_for_all_namespaces(_request_timeout=TIMEOUT_SECONDS).items:
        waiting = None
        restarts = 0
        for cs in item.status.container_statuses or []:
            restarts += cs.restart_count or 0
            if waiting is None and cs.state and cs.state.waiting:
                waiting = cs.state.waiting.reason or "Waiting"
        pods.append(
            Pod(
                namespace=item.metadata.namespace,
                name=item.metadata.name,
                phase=item.status.phase or "Unknown",
                waiting_reason=waiting,
                restarts=restarts,
            )
        )
    return nodes, pods