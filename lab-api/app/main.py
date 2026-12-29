"""Lab API v0: read-only JSON about the cluster, for Homepage customapi cards."""

import os

from fastapi import FastAPI, HTTPException

from app import cluster, summary

EXPECTED_NODES = int(os.environ.get("EXPECTED", "3"))

app = FastAPI(title="Lab API", version=os.environ.get("LAB_API_VERSION", "dev"))


@app.get("/healthz")
def healthz() -> dict:
    # Liveness and readiness. Deliberately does NOT call the Kubernetes API: if etcd
    # loses quorum, this pod should stay up and say so through /api/v1/status.
    return {"ok": True}


@app.get("/api/v1/status")
def status() -> dict:
    try:
        nodes, pods = cluster.collect()
    except Exception as exc:  # any failure talking to the API server
        raise HTTPException(status_code=503, detail=f"cluster unreachable: {type(exc).__name__}")
    return summary.summarize(nodes, pods, EXPECTED_NODES)

@app.get("/api/v1/nodes")
def list_nodes() -> dict:
    try:
        node_list, _pods = cluster.collect()
    except Exception as exc:  # any failure talking to the API server
        raise HTTPException(status_code=503, detail=f"cluster unreachable: {type(exc).__name__}")
    return {
        "nodes_expected": EXPECTED_NODES,
        "nodes": [{"name": n.name, "ready": n.ready} for n in sorted(node_list, key=lambda n: n.name)]
    }
