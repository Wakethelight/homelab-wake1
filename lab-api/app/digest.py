"""The daily Discord digest. Run as:  python -m app.digest

Environment:
  URL            Discord webhook URL (from the lab-pulse Secret)
  EXPECTED       how many nodes there should be
  DASHBOARD_URL  link shown at the bottom of the message
"""

import json
import os
import sys
import urllib.error
import urllib.request

from app import cluster, summary

DISCORD_LIMIT = 1900  # Discord rejects content over 2000 characters


def main() -> int:
    url = os.environ["URL"]
    expected = int(os.environ.get("EXPECTED", "3"))
    dashboard = os.environ.get("DASHBOARD_URL", "")

    nodes, pods = cluster.collect()
    message = summary.format_digest(summary.summarize(nodes, pods, expected), dashboard)

    request = urllib.request.Request(
        url,
        data=json.dumps({"content": message[:DISCORD_LIMIT]}).encode(),
        headers={
            "Content-Type": "application/json",
            # Discord's edge rejects the default Python-urllib User-Agent with a 403.
            "User-Agent": "lab-digest/0.1 (homelab-wake1)",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            print(f"discord answered {response.status}")
    except urllib.error.HTTPError as err:
        # Print the status code only. Never print the request or the URL: it is a secret.
        print(f"discord answered {err.code}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
