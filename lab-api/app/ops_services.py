"""What the ops console may restart. ops.py acts on this list, and the live map links to it.

The name in the URL -> (namespace, deployment). Adding a line here does nothing until
k8s/ops/ops-rbac.yaml grants the same deployment. Both have to agree.
"""

SERVICES = {
    "homepage": ("homepage", "homepage"),
    "kuma": ("kuma", "uptime-kuma"),
    "sandbox-web": ("sandbox", "web"),
}