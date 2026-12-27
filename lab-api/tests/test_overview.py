"""Rules and failure behavior of the live map API. No cluster needed."""

import json
import unittest
from datetime import UTC, datetime, timedelta

from fastapi.encoders import jsonable_encoder

from app import overview
from app.overview_core import build, cronjob_state, deployment_state, node_state

NOW = datetime(2026, 12, 28, 12, 0, tzinfo=UTC)


def ago(**kwargs):
    return NOW - timedelta(**kwargs)


def source(value, ok=True, age=0):
    return {"ok": ok, "age_seconds": age, "value": value}


def web(answers=True, settled=True, want=2, ready=2):
    return {"name": "web", "namespace": "sandbox", "want": want, "ready": ready,
            "settled": settled, "answers": answers}


def cluster(*deployments):
    return {"nodes": [{"name": "pi-node1", "ready": True, "cordoned": False}],
            "deployments": list(deployments), "cronjobs": []}


HOT = {"pi-node1": {"temp_c": 90.0, "disk_pct": 20.0}}
COOL = {"pi-node1": {"temp_c": 50.0, "disk_pct": 20.0}}


class CronJobRules(unittest.TestCase):
    def check(self, expected, suspended=False, running=False, schedule=None, success=None):
        self.assertEqual(cronjob_state(suspended, running, schedule, success, NOW)[0], expected)

    def test_suspended_is_off_even_if_the_last_run_failed(self):
        self.check("off", suspended=True, schedule=ago(days=1))

    def test_never_scheduled_is_off(self):
        self.check("off")

    def test_success_after_the_last_schedule_is_up(self):
        self.check("up", schedule=ago(minutes=5), success=ago(minutes=4))

    def test_a_run_in_progress_is_up(self):
        self.check("up", running=True, schedule=ago(minutes=1), success=ago(days=7))

    def test_finished_without_success_is_a_warning(self):
        self.check("warn", schedule=ago(minutes=1), success=ago(days=1))

    def test_never_succeeded_is_a_warning(self):
        self.check("warn", schedule=ago(hours=1))

    def test_a_stuck_run_is_a_warning(self):
        self.check("warn", running=True, schedule=ago(minutes=30), success=ago(days=1))


class OtherRules(unittest.TestCase):
    def test_nodes(self):
        self.assertEqual(node_state(True, False, 50, 20)[0], "up")
        self.assertEqual(node_state(True, False, 80, 20)[0], "warn")
        self.assertEqual(node_state(True, False, 50, 81)[0], "warn")
        self.assertEqual(node_state(False, False, None, None)[0], "down")
        self.assertEqual(node_state(False, True, None, None)[0], "maintenance")

    def test_deployments(self):
        self.assertEqual(deployment_state(1, 1, True)[0], "up")
        self.assertEqual(deployment_state(2, 1, False)[0], "warn")
        self.assertEqual(deployment_state(2, 2, False)[0], "warn")
        self.assertEqual(deployment_state(1, 0, False)[0], "down")
        self.assertEqual(deployment_state(0, 0, True)[0], "off")


class Build(unittest.TestCase):
    def item(self, result, item_id):
        return next(i for i in result["items"] if i["id"] == item_id)

    def test_all_good(self):
        r = build(source(cluster(web())), source(COOL), source([{"id": 1, "name": "gw", "status": 1}]), NOW)
        self.assertEqual((r["status"], r["problems"]), ("up", []))

    def test_sandbox_faults_show_a_symptom_and_no_counts(self):
        ready_but_silent = web(answers=False)
        scaled_to_zero = web(answers=False, want=0, ready=0)
        results = [build(source(cluster(w)), source(COOL), source([]), NOW)
                   for w in (ready_but_silent, scaled_to_zero)]
        found = [self.item(r, "deployment/sandbox/web") for r in results]
        self.assertEqual(found[0]["state"], "down")
        self.assertEqual(found[0], found[1])  # two causes, one identical symptom

    def test_prometheus_down_marks_readings_unknown_and_keeps_the_rest(self):
        r = build(source(cluster()), source(HOT, ok=False, age=300), source([]), NOW)
        node = self.item(r, "node/pi-node1")
        self.assertEqual(node["state"], "up")
        self.assertEqual(node["readings"], {"state": "unknown", "temp_c": 90.0, "disk_pct": 20.0, "age_seconds": 300})
        self.assertEqual(r["status"], "unknown")

    def test_kubernetes_down_is_unknown_not_gone(self):
        r = build(source(cluster(web()), ok=False, age=60), source(COOL), source([]), NOW)
        self.assertEqual({i["state"] for i in r["items"]}, {"unknown"})

    def test_down_monitors_are_problems(self):
        r = build(source(cluster()), source(COOL), source([{"id": 7, "name": "gw", "status": 0}]), NOW)
        self.assertEqual((r["status"], r["problems"]), ("down", ["monitor/7"]))

    def test_result_is_json(self):
        json.dumps(jsonable_encoder(build(source(None, False, None), source(None, False, None),
                                          source(None, False, None), NOW)))


class SourceCache(unittest.TestCase):
    def test_failure_keeps_the_last_good_answer(self):
        replies = iter([{"a": 1}])
        s = overview.Source("test", lambda: next(replies))
        self.assertEqual(s.read()["value"], {"a": 1})
        s.next_try = 0.0  # pretend the cache expired; the second call raises
        again = s.read()
        self.assertEqual((again["ok"], again["value"]), (False, {"a": 1}))


if __name__ == "__main__":
    unittest.main()