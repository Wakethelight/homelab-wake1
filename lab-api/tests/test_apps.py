"""Imports the real web apps, so a typo in main.py or ops.py fails the pull request.

Calls the functions directly, so no cluster and no test client are needed.
"""

import os
import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from fastapi import HTTPException

import app.main
from app import ops

REQUEST = SimpleNamespace(method="GET", url=SimpleNamespace(path="/status"))
ME = "me@example.com"


class MainTest(unittest.TestCase):
    def test_healthz(self):
        self.assertEqual(app.main.healthz(), {"ok": True})
    def test_version_is_not_typed_in_the_code(self):
        # The workflow puts the real one in the image. Outside an image it is "dev".
        self.assertEqual(app.main.app.version, os.environ.get("LAB_API_VERSION", "dev"))


@patch("app.ops.audit")
class OpsTest(unittest.TestCase):
    def assert_refused(self, code, func, *args):
        with self.assertRaises(HTTPException) as caught:
            func(*args)
        self.assertEqual(caught.exception.status_code, code)

    def test_empty_allowlist_refuses_everyone(self, _audit):
        with patch.dict(os.environ, {"OPS_ALLOWED_USERS": ""}):
            self.assert_refused(403, ops.caller, REQUEST, ME)
            self.assert_refused(403, ops.caller, REQUEST, None)

    def test_only_listed_users_get_in(self, _audit):
        with patch.dict(os.environ, {"OPS_ALLOWED_USERS": ME}):
            self.assertEqual(ops.caller(REQUEST, "Me@Example.com"), ME)
            self.assert_refused(403, ops.caller, REQUEST, "friend@example.com")
            self.assert_refused(403, ops.caller, REQUEST, None)

    def test_refused_requests_never_reach_the_cluster(self, _audit):
        with patch("app.ops.apis") as apis:
            self.assert_refused(403, ops.redeploy, "homepage", ME, None)
            self.assert_refused(404, ops.redeploy, "lab-api", ME, "redeploy")
            apis.assert_not_called()

    def test_one_unreadable_service_does_not_hide_the_others(self, _audit):
        apps = MagicMock()
        apps.read_namespaced_deployment.side_effect = RuntimeError("boom")
        self.assertEqual(ops.service_status(apps, "kuma")["problem"], "unknown")

    def test_redeploy_patches_the_listed_deployment(self, audit):
        apps = MagicMock()
        with patch("app.ops.apis", return_value=(MagicMock(), apps)):
            self.assertTrue(ops.redeploy("homepage", ME, "redeploy")["ok"])
        self.assertEqual(apps.patch_namespaced_deployment.call_args.args[:2], ("homepage", "homepage"))
        audit.assert_called_once_with(ME, "redeploy", "homepage", "ok")


if __name__ == "__main__":
    unittest.main()