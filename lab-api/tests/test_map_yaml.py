"""The rules for map.yaml, and a check of the real file. No cluster needed."""

import unittest
from datetime import UTC, datetime
from pathlib import Path

import yaml

from app.overview_core import build, check_plan, plan_state

MAP_FILE = Path(__file__).resolve().parents[2] / "k8s" / "map" / "map.yaml"
NOW = datetime(2026, 12, 29, 12, 0, tzinfo=UTC)


def source(value, ok=True):
    return {"ok": ok, "age_seconds": 0, "value": value}


def plan(items, lines=()):
    return source(check_plan({"items": items, "lines": list(lines)}))


def result(the_plan, monitors=()):
    facts = {"nodes": [], "cronjobs": [], "deployments": [
        {"name": "grafana", "namespace": "monitoring", "want": 1, "ready": 1, "settled": True, "answers": None}]}
    return build(source(facts), source({}), source(list(monitors)), NOW, the_plan)


GW = {"id": "pi-gw", "name": "pi-gw", "area": "home", "check": "pi-gw SSH"}
VPN = {"id": "vpn", "name": "VPN gateway", "area": "ephemeral", "built": False, "week": 7}
AKS = {"id": "aks", "name": "AKS", "area": "ephemeral"}


class PlanState(unittest.TestCase):
    def test_planned_shows_the_week_in_every_area(self):
        self.assertEqual(plan_state(False, 7, "ephemeral"), ("planned", "Week 7"))
        self.assertEqual(plan_state(False, 8, "home"), ("planned", "Week 8"))

    def test_built_azure_is_not_connected_yet(self):
        for area in ("core", "ephemeral"):
            self.assertEqual(plan_state(True, None, area), ("not-connected", "not connected yet"))

    def test_the_rest_is_not_checked(self):
        self.assertEqual(plan_state(True, None, "outside"), ("listed", "not checked"))


class RealFile(unittest.TestCase):
    def test_map_yaml_is_valid(self):
        check_plan(yaml.safe_load(MAP_FILE.read_text(encoding="utf-8")))


class CheckPlan(unittest.TestCase):
    def assert_refused(self, reason, items, lines=()):
        with self.assertRaisesRegex(ValueError, reason):
            check_plan({"items": items, "lines": list(lines)})

    def test_mistakes_are_named(self):
        self.assert_refused("twice", [AKS, AKS])
        self.assert_refused("area 'azure'", [{**AKS, "area": "azure"}])
        self.assert_refused("need a week", [{**AKS, "built": False}])
        self.assert_refused("'askk'", [AKS], [{"from": "askk", "to": "aks"}])
        self.assert_refused("name", [{"id": "aks"}])
        with self.assertRaises(ValueError):
            check_plan(None)  # an empty file


class Build(unittest.TestCase):
    def test_a_kuma_check_decides_the_state(self):
        def state(monitors):
            return next(i for i in result(plan([GW]), monitors)["items"] if i["id"] == "pi-gw")["state"]
        self.assertEqual(state([{"id": 1, "name": "pi-gw SSH", "status": 1}]), "up")
        self.assertEqual(state([{"id": 1, "name": "pi-gw SSH", "status": 0}]), "down")
        self.assertEqual(state([]), "unknown")

    def test_a_broken_gateway_is_one_problem_not_two(self):
        r = result(plan([GW]), [{"id": 1, "name": "pi-gw SSH", "status": 0}])
        self.assertEqual(r["problems"], ["monitor/1"])

    def test_items_from_the_map_are_never_problems(self):
        r = result(plan([VPN, AKS]))
        self.assertEqual((r["status"], r["problems"]), ("up", []))

    def test_lines(self):
        lines = [{"from": "pi-gw", "to": "vpn"}, {"from": "deployment/monitoring/grafana", "to": "aks"},
                 {"from": "deployment/monitoring/gone", "to": "aks"}, {"from": "aks", "to": "core"}]
        r = result(plan([GW, VPN, AKS], lines))
        self.assertEqual([n["state"] for n in r["lines"]], ["planned", "built", "missing", "built"])

    def test_a_broken_map_file_is_a_silent_source(self):
        r = result(source(None, ok=False))
        self.assertEqual((r["status"], len(r["items"]), r["lines"]), ("unknown", 1, []))


if __name__ == "__main__":
    unittest.main()