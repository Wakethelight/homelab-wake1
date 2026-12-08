import json
import unittest

from app.summary import (
    AMBER,
    GREEN,
    RED,
    Node,
    Pod,
    build_embed,
    kuma_push_url,
    pod_state,
    pod_unhealthy,
    summarize,
)

THREE_READY = [Node("pi-node1", True), Node("pi-node2", True), Node("pi-node3", True)]
TWO_READY = [Node("pi-node2", True), Node("pi-node3", True)]
NOW = "2026-12-08T12:00:00+00:00"


def field(embed, name):
    return next((f for f in embed["fields"] if f["name"] == name), None)


class PodHealth(unittest.TestCase):
    def test_running_is_healthy(self):
        self.assertFalse(pod_unhealthy(Pod("pulse", "a", "Running")))

    def test_finished_job_pod_is_healthy(self):
        self.assertFalse(pod_unhealthy(Pod("pulse", "a", "Succeeded")))

    def test_pending_is_unhealthy(self):
        self.assertTrue(pod_unhealthy(Pod("pulse", "a", "Pending")))

    def test_crashloop_is_unhealthy_even_though_phase_is_running(self):
        self.assertTrue(pod_unhealthy(Pod("pulse", "a", "Running", "CrashLoopBackOff")))


class PodState(unittest.TestCase):
    def test_running(self):
        self.assertEqual(pod_state(Pod("pulse", "a", "Running")), "Running")

    def test_succeeded_shows_as_completed(self):
        self.assertEqual(pod_state(Pod("pulse", "a", "Succeeded")), "Completed")

    def test_waiting_reason_wins_over_phase(self):
        self.assertEqual(pod_state(Pod("pulse", "a", "Running", "CrashLoopBackOff")), "CrashLoopBackOff")


class Summary(unittest.TestCase):
    def test_all_good(self):
        s = summarize(THREE_READY, [Pod("pulse", "a", "Running")], expected=3)
        self.assertEqual(s["status"], "ok")
        self.assertEqual(s["severity"], "ok")
        self.assertEqual((s["nodes_ready"], s["nodes_expected"], s["pods_not_running"]), (3, 3, 0))

    def test_missing_node_is_degraded_and_critical(self):
        s = summarize(TWO_READY, [], expected=3)
        self.assertEqual(s["status"], "degraded")
        self.assertEqual(s["severity"], "critical")
        self.assertEqual((s["nodes_ready"], s["nodes_expected"]), (2, 3))

    def test_notready_node_does_not_count(self):
        s = summarize([Node("a", True), Node("b", False)], [], expected=2)
        self.assertEqual(s["nodes_ready"], 1)
        self.assertEqual(s["status"], "degraded")

    def test_bad_pod_is_listed_and_is_a_warning(self):
        s = summarize(THREE_READY, [Pod("pulse", "crashme", "Running", "CrashLoopBackOff")], expected=3)
        self.assertEqual(s["status"], "degraded")
        self.assertEqual(s["severity"], "warning")
        self.assertEqual(s["unhealthy_pods"], ["pulse/crashme"])
        self.assertEqual(s["unhealthy_detail"], [{"pod": "pulse/crashme", "state": "CrashLoopBackOff"}])

    def test_pod_states_are_counted(self):
        pods = [
            Pod("a", "1", "Running"),
            Pod("a", "2", "Running"),
            Pod("a", "3", "Succeeded"),
            Pod("b", "4", "Pending"),
        ]
        s = summarize(THREE_READY, pods, expected=3)
        self.assertEqual(s["pod_states"], {"Running": 2, "Completed": 1, "Pending": 1})
        self.assertEqual(s["pods_total"], 4)

    def test_namespaces_count_total_and_unhealthy(self):
        pods = [Pod("a", "1", "Running"), Pod("a", "2", "Pending"), Pod("b", "3", "Running")]
        s = summarize(THREE_READY, pods, expected=3)
        self.assertEqual(s["namespaces"], {"a": {"total": 2, "unhealthy": 1}, "b": {"total": 1, "unhealthy": 0}})


class Embed(unittest.TestCase):
    def test_green_when_all_good(self):
        embed = build_embed(summarize(THREE_READY, [Pod("pulse", "a", "Running")], 3), "http://d", NOW)
        self.assertEqual(embed["color"], GREEN)
        self.assertEqual(embed["title"], "Lab digest: all clear")
        self.assertIn("**3/3** nodes Ready", embed["description"])

    def test_amber_when_a_pod_is_unhealthy(self):
        embed = build_embed(summarize(THREE_READY, [Pod("pulse", "a", "Pending")], 3), "http://d", NOW)
        self.assertEqual(embed["color"], AMBER)

    def test_red_when_a_node_is_missing(self):
        embed = build_embed(summarize(TWO_READY, [], 3), "http://d", NOW)
        self.assertEqual(embed["color"], RED)
        self.assertIn("⚫ 1 missing", field(embed, "Nodes")["value"])

    def test_no_attention_field_when_healthy(self):
        embed = build_embed(summarize(THREE_READY, [Pod("pulse", "a", "Running")], 3), "http://d", NOW)
        self.assertIsNone(field(embed, "Needs attention"))

    def test_attention_lists_pod_and_state(self):
        pods = [Pod("pulse", "crashme", "Running", "CrashLoopBackOff")]
        embed = build_embed(summarize(THREE_READY, pods, 3), "http://d", NOW)
        self.assertIn("`pulse/crashme` CrashLoopBackOff", field(embed, "Needs attention")["value"])

    def test_attention_is_capped_at_ten(self):
        pods = [Pod("x", f"p{i:02d}", "Pending") for i in range(12)]
        embed = build_embed(summarize(THREE_READY, pods, 3), "http://d", NOW)
        value = field(embed, "Needs attention")["value"]
        self.assertIn("(+2 more)", value)
        self.assertNotIn("p11", value)

    def test_every_field_value_is_filled_and_within_discord_limit(self):
        pods = [Pod(f"namespace-{i}", "a" * 200, "Pending") for i in range(30)]
        for embed in (
            build_embed(summarize([], [], 3), "", NOW),
            build_embed(summarize(THREE_READY, pods, 3), "http://d", NOW),
        ):
            for f in embed["fields"]:
                self.assertTrue(f["value"])
                self.assertLessEqual(len(f["value"]), 1024)

    def test_dashboard_link_is_optional(self):
        s = summarize(THREE_READY, [], 3)
        self.assertEqual(build_embed(s, "http://d", NOW)["url"], "http://d")
        self.assertNotIn("url", build_embed(s, "", NOW))

    def test_embed_is_json_serializable(self):
        json.dumps(build_embed(summarize(THREE_READY, [Pod("pulse", "a", "Running")], 3), "http://d", NOW))

class Restarts(unittest.TestCase):
    PODS = [
        Pod("pulse", "a", "Running", restarts=0),
        Pod("kube-system", "b", "Running", restarts=3),
        Pod("sandbox", "c", "Running", "CrashLoopBackOff", restarts=12),
    ]

    def test_restarts_are_totaled_and_sorted_highest_first(self):
        s = summarize(THREE_READY, self.PODS, 3)
        self.assertEqual(s["restarts_total"], 15)
        self.assertEqual([d["pod"] for d in s["restarting"]], ["sandbox/c", "kube-system/b"])

    def test_restarts_field_is_hidden_when_there_are_none(self):
        embed = build_embed(summarize(THREE_READY, [Pod("pulse", "a", "Running")], 3), "", NOW)
        self.assertFalse(any(f["name"].startswith("Restarts") for f in embed["fields"]))

    def test_restarts_field_lists_pods_and_total(self):
        embed = build_embed(summarize(THREE_READY, self.PODS, 3), "", NOW)
        f = next(f for f in embed["fields"] if f["name"].startswith("Restarts"))
        self.assertEqual(f["name"], "Restarts (15 total)")
        self.assertIn("`sandbox/c` 12", f["value"])

    def test_restarts_field_is_capped_at_five(self):
        pods = [Pod("x", f"p{i}", "Running", restarts=i + 1) for i in range(7)]
        embed = build_embed(summarize(THREE_READY, pods, 3), "", NOW)
        f = next(f for f in embed["fields"] if f["name"].startswith("Restarts"))
        self.assertIn("(+2 more)", f["value"])

    def test_attention_line_shows_restarts(self):
        embed = build_embed(summarize(THREE_READY, self.PODS, 3), "", NOW)
        self.assertIn("`sandbox/c` CrashLoopBackOff · 12 restarts", field(embed, "Needs attention")["value"])
        
class KumaUrl(unittest.TestCase):
    def test_replaces_the_stored_query(self):
        url = kuma_push_url("http://h:3001/api/push/TOKEN?status=up&msg=OK&ping=", "down", "x y")
        self.assertEqual(url, "http://h:3001/api/push/TOKEN?status=down&msg=x+y")

    def test_works_when_the_stored_url_has_no_query(self):
        url = kuma_push_url("http://h:3001/api/push/TOKEN", "up", "ok")
        self.assertEqual(url, "http://h:3001/api/push/TOKEN?status=up&msg=ok")


if __name__ == "__main__":
    unittest.main()