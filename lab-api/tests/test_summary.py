import unittest

from app.summary import Node, Pod, format_digest, pod_unhealthy, summarize

THREE_READY = [Node("pi-node1", True), Node("pi-node2", True), Node("pi-node3", True)]
TWO_READY = [Node("pi-node2", True), Node("pi-node3", True)]


class PodHealth(unittest.TestCase):
    def test_running_is_healthy(self):
        self.assertFalse(pod_unhealthy(Pod("pulse", "a", "Running")))

    def test_finished_job_pod_is_healthy(self):
        self.assertFalse(pod_unhealthy(Pod("pulse", "a", "Succeeded")))

    def test_pending_is_unhealthy(self):
        self.assertTrue(pod_unhealthy(Pod("pulse", "a", "Pending")))

    def test_crashloop_is_unhealthy_even_though_phase_is_running(self):
        self.assertTrue(pod_unhealthy(Pod("pulse", "a", "Running", "CrashLoopBackOff")))


class Summary(unittest.TestCase):
    def test_all_good(self):
        s = summarize(THREE_READY, [Pod("pulse", "a", "Running")], expected=3)
        self.assertEqual(s["status"], "ok")
        self.assertEqual((s["nodes_ready"], s["nodes_expected"], s["pods_not_running"]), (3, 3, 0))

    def test_missing_node_is_degraded(self):
        s = summarize(TWO_READY, [], expected=3)
        self.assertEqual(s["status"], "degraded")
        self.assertEqual((s["nodes_ready"], s["nodes_expected"]), (2, 3))

    def test_notready_node_does_not_count(self):
        s = summarize([Node("a", True), Node("b", False)], [], expected=2)
        self.assertEqual(s["nodes_ready"], 1)
        self.assertEqual(s["status"], "degraded")

    def test_bad_pod_is_listed_and_degrades(self):
        s = summarize(THREE_READY, [Pod("pulse", "crashme", "Running", "CrashLoopBackOff")], expected=3)
        self.assertEqual(s["status"], "degraded")
        self.assertEqual(s["unhealthy_pods"], ["pulse/crashme"])


class Digest(unittest.TestCase):
    def test_message_matches_old_digest_layout(self):
        s = summarize(TWO_READY, [], expected=3)
        text = format_digest(s, "http://kuma.lab.internal/status/lab")
        self.assertEqual(
            text,
            "Lab digest: 2 of 3 nodes Ready\n"
            "pi-node2  Ready\n"
            "pi-node3  Ready\n"
            "Pods not Running: 0\n"
            "Dashboard: http://kuma.lab.internal/status/lab",
        )

    def test_unhealthy_pods_are_capped_at_ten(self):
        pods = [Pod("x", f"p{i:02d}", "Pending") for i in range(12)]
        text = format_digest(summarize(THREE_READY, pods, expected=3), "d")
        self.assertIn("(+2 more)", text)


if __name__ == "__main__":
    unittest.main()
