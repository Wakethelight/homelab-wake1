import json
import unittest

import app.triage  # noqa: F401  (importing it here catches a broken module in CI)
from app import triage_core as core

GOOD = {
    "status": "broken",
    "cause": "The image tag does not exist.",
    "evidence": ["ImagePullBackOff on web-2"],
    "confidence": "high",
    "next_check": "kubectl -n sandbox describe pod web-2",
    "fix": "Set the image back.",
}


def reply(text, **extra):
    return {
        "status": "completed",
        "output": [
            {"type": "reasoning", "summary": []},
            {"type": "message", "content": [{"type": "output_text", "text": text}]},
        ],
        "usage": {"input_tokens": 1200, "output_tokens": 300},
        **extra,
    }


class Redaction(unittest.TestCase):
    def test_secrets_are_removed(self):
        cases = [
            "https://discord.com/api/webhooks/123/SENSITIVE",
            "http://kuma:3001/api/push/SENSITIVE?status=up",
            "Authorization: Bearer SENSITIVE.abc",
            "eyJhbGciOi.SENSITIVE.sig",
            "password=SENSITIVE",
            '{"client_secret": "SENSITIVE"}',
            "DB_PASSWORD: SENSITIVE",
            "AccountKey=SENSITIVE==;x",
            "-----BEGIN RSA PRIVATE KEY-----\nSENSITIVE\n-----END RSA PRIVATE KEY-----",
            "SENSITIVE" * 6,
        ]
        for text in cases:
            with self.subTest(text=text[:30]):
                self.assertNotIn("SENSITIVE", core.redact(text))

    def test_useful_facts_survive(self):
        for text in (
            "Back-off pulling image ghcr.io/wakethelight/lab-api:9.9.9",
            'MountVolume.SetUp failed for volume "cfg" : configmap "web-config-v2" not found',
            "Readiness probe failed: HTTP probe failed with statuscode: 404",
        ):
            self.assertEqual(core.redact(text), text)

    def test_nested_values_are_redacted(self):
        text = core.evidence_text({"pods": [{"log": "token=SENSITIVE"}]})
        self.assertNotIn("SENSITIVE", text)

    def test_evidence_is_capped(self):
        text = core.evidence_text({"log": "a b " * 20_000})
        self.assertLessEqual(len(text), core.EVIDENCE_LIMIT + 20)
        self.assertTrue(text.endswith("[truncated]"))


class Request(unittest.TestCase):
    def test_nothing_is_stored_and_the_format_is_strict(self):
        body = core.build_request("triage", "{}")
        self.assertIs(body["store"], False)
        self.assertTrue(body["text"]["format"]["strict"])
        self.assertEqual(set(core.SCHEMA["required"]), set(core.SCHEMA["properties"]))


class Answer(unittest.TestCase):
    def test_reads_a_good_answer(self):
        self.assertEqual(core.parse_answer(reply(json.dumps(GOOD))), GOOD)

    def test_rejects_unusable_answers(self):
        bad = [
            reply("not json"),
            reply(json.dumps({"status": "broken"})),
            reply(json.dumps({**GOOD, "status": "fine"})),
            {"status": "completed", "output": []},
            reply("{}", status="incomplete", incomplete_details={"reason": "max_output_tokens"}),
        ]
        for response in bad:
            with self.assertRaises(core.BadAnswer):
                core.parse_answer(response)


class Message(unittest.TestCase):
    def test_the_answer_is_hidden(self):
        lines = core.build_message("sandbox", GOOD, "usage")["content"].split("\n")
        for line in lines[1:-1]:
            self.assertTrue(line.startswith("||") and line.endswith("||"), line)
        self.assertNotIn("image", lines[0])

    def test_model_text_cannot_break_out(self):
        nasty = {**GOOD, "cause": "|| @everyone see https://evil.example ```\nrun this"}
        message = core.build_message("sandbox", nasty, "usage")
        self.assertNotIn("evil.example", message["content"])
        self.assertNotIn("```", message["content"])
        self.assertEqual(message["allowed_mentions"], {"parse": []})

    def test_fits_in_one_discord_message(self):
        long = {k: "x" * 5000 if isinstance(v, str) else ["y" * 5000] * 9 for k, v in GOOD.items()}
        long.update(status="broken", confidence="high")
        content = core.build_message("sandbox", long, "usage")["content"]
        self.assertLess(len(content), core.DISCORD_LIMIT)
        self.assertTrue(content.endswith("usage"))


if __name__ == "__main__":
    unittest.main()
