"""Which app runs where. No cluster and no Prometheus needed."""

import unittest
from datetime import UTC, datetime
from unittest.mock import patch

from app import ops, overview
from app.overview_core import app_name, build, where_it_runs

NOW = datetime(2026, 12, 30, 12, 0, tzinfo=UTC)


def pod(app, node, namespace="monitoring", **extra):
    return {"namespace": namespace, "replicaset": f"{app}-7d9f8c6b5", "node": node,
            "memory_mb": 100, "restarts": 1, "keeps_data": False, **extra}


def source(value, ok=True):
    return {"ok": ok, "age_seconds": 0, "value": value}


def result(deployments, pods, ops_names=None):
    facts = {"nodes": [], "cronjobs": [], "deployments": [
        {"namespace": ns, "name": name, "want": 1, "ready": 1, "settled": True, "answers": None}
        for ns, name in deployments]}
    return build(source(facts), source({}), source([]), NOW, pods=pods, ops=ops_names)["items"]


class Places(unittest.TestCase):
    def test_app_name_drops_only_the_last_part(self):
        self.assertEqual(app_name("web-7d9f8c6b5"), "web")
        self.assertEqual(app_name("prometheus-kube-state-metrics-5f6d"), "prometheus-kube-state-metrics")

    def test_one_pod(self):
        self.assertEqual(where_it_runs([pod("grafana", "pi-node2", keeps_data=True)]), {
            ("monitoring", "grafana"): {"nodes": ["pi-node2"], "pods": 1, "memory_mb": 100, "restarts": 1, "keeps_data": True}})

    def test_copies_are_added_up_and_nodes_listed_once(self):
        web = where_it_runs([pod("web", "pi-node3"), pod("web", "pi-node1"), pod("web", "pi-node3")])[("monitoring", "web")]
        self.assertEqual((web["pods"], web["memory_mb"], web["restarts"]), (3, 300, 3))
        self.assertEqual(web["nodes"], ["pi-node1", "pi-node3"])

    def test_same_name_in_two_namespaces_stays_apart(self):
        self.assertEqual(len(where_it_runs([pod("web", "pi-node1", "a"), pod("web", "pi-node1", "b")])), 2)


class NoSpoilers(unittest.TestCase):
    def test_the_sandbox_never_gets_a_place(self):
        items = result([("sandbox", "web")], source([pod("web", "pi-node1", "sandbox")]))
        self.assertIsNone(items[0]["runs"])

    def test_prometheus_is_never_asked_about_the_sandbox(self):
        for name, query in overview.POD_QUERIES.items():
            self.assertIn('namespace!~"kube-system|sandbox"', query, name)


class Build(unittest.TestCase):
    def test_an_app_without_a_pod_has_no_place(self):
        self.assertIsNone(result([("a", "gone")], source([pod("web", "pi-node1")]))[0]["runs"])

    def test_silence_keeps_the_last_place(self):
        items = result([("monitoring", "web")], source([pod("web", "pi-node1")], ok=False))
        self.assertEqual(items[0]["runs"]["nodes"], ["pi-node1"])

    def test_ops_name(self):
        names = {v: k for k, v in ops.SERVICES.items()}
        items = result([("kuma", "uptime-kuma"), ("monitoring", "grafana")], None, names)
        self.assertEqual({i["name"]: i["ops"] for i in items}, {"uptime-kuma": "kuma", "grafana": None})


class Fetch(unittest.TestCase):
    def test_no_pods_at_all_counts_as_silence(self):
        with patch("app.overview.prometheus", return_value=[]), self.assertRaises(LookupError):
            overview.fetch_pods()


if __name__ == "__main__":
    unittest.main()