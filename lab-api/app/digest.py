"""The daily Discord digest. Run as:  python -m app.digest

Environment:
  URL            Discord webhook URL (from the lab-pulse Secret); not needed with DRY=1
  EXPECTED       how many nodes there should be
  DASHBOARD_URL  link on the embed title
  KUMA_PUSH_URL  optional Kuma Push monitor URL (kuma-push Secret, key lab_digest)
  DRY            set to 1 to print the embed JSON instead of posting
"""

import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone

from app import cluster, summary

# Discord's edge rejects the default Python-urllib User-Agent with a 403.
USER_AGENT = "lab-digest/0.1 (homelab-wake1)"


def kuma_push(status: str, msg: str) -> None:
    """Tell Kuma the digest job ran. Optional, and it never prints the URL: it holds a token."""
    base = os.environ.get("KUMA_PUSH_URL")
    if not base:
        print("KUMA_PUSH_URL not set, skipping push")
        return
    request = urllib.request.Request(
        summary.kuma_push_url(base, status, msg),
        headers={"User-Agent": USER_AGENT},
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            print(f"kuma answered {response.status}")
    except OSError as err:  # HTTPError and URLError are both OSError
        print(f"kuma push failed: {type(err).__name__}", file=sys.stderr)


def main() -> int:
    dry = os.environ.get("DRY") == "1"
    expected = int(os.environ.get("EXPECTED", "3"))
    dashboard = os.environ.get("DASHBOARD_URL", "")

    try:
        nodes, pods = cluster.collect()
    except Exception as err:
        print(f"cluster collect failed: {type(err).__name__}", file=sys.stderr)
        if not dry:
            kuma_push("down", "cluster collect failed")
        return 1

    embed = summary.build_embed(
        summary.summarize(nodes, pods, expected),
        dashboard,
        datetime.now(timezone.utc).isoformat(),
    )
    payload = {"embeds": [embed], "allowed_mentions": {"parse": []}}

    if dry:
        print(json.dumps(payload, indent=2))
        return 0

    request = urllib.request.Request(
        os.environ["URL"],
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json", "User-Agent": USER_AGENT},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            print(f"discord answered {response.status}")
    except urllib.error.HTTPError as err:
        # Print the status code only. Never print the request or the URL: it is a secret.
        print(f"discord answered {err.code}", file=sys.stderr)
        kuma_push("down", f"discord answered {err.code}")
        return 1
    except OSError as err:
        print(f"discord post failed: {type(err).__name__}", file=sys.stderr)
        kuma_push("down", "discord post failed")
        return 1

    kuma_push("up", "digest posted")
    return 0


if __name__ == "__main__":
    sys.exit(main())