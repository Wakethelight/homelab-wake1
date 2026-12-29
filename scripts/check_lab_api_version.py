"""Fails when something in the repo disagrees about the lab-api version.

Usage: python scripts/check_lab_api_version.py [base]
With a base (origin/main, for example) it also fails when the app changed since then
but the version did not. Needs kubectl and git, but no cluster.
"""

import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = "k8s/lab-api-image/kustomization.yaml"
IMAGE = "ghcr.io/wakethelight/lab-api"
IMAGE_LINE = re.compile(r"image:\s*[\"']?(" + re.escape(IMAGE) + r"(?![\w-])[^\s\"']*)")
APP_FILES = ["lab-api/app", "lab-api/Dockerfile", "lab-api/requirements.txt"]

# These stay on their own version on purpose. Everything else follows SOURCE.
PINNED = {
    "k8s/ingress-f5/demo.yaml": "0.1.2",
    "k8s/ingress-f5-b/demo.yaml": "0.1.2",
    "k8s/sandbox/app.yaml": "0.1.2",
}


def run(*command: str) -> subprocess.CompletedProcess:
    return subprocess.run(command, cwd=ROOT, capture_output=True, text=True, encoding="utf-8")


def read_version(text: str) -> str:
    match = re.search(r'^\s*newTag: "(\d+\.\d+\.\d+)"\s*$', text, re.MULTILINE)
    return match.group(1) if match else ""


def wrong_images(rendered: str, version: str) -> list[str]:
    """Every lab-api image in the rendered YAML that is not exactly IMAGE:version."""
    wrong = []
    for image in IMAGE_LINE.findall(rendered):
        if image != IMAGE + ":" + version  :
            wrong.append(image)
    return wrong


def check_manifests(version: str) -> list[str]:
    problems = []
    followers = {}  # folder -> how many lab-api images its files hold
    for path in sorted((ROOT / "k8s").rglob("*.yaml")):
        name = path.relative_to(ROOT).as_posix()
        for image in IMAGE_LINE.findall(path.read_text(encoding="utf-8")):
            tag = image.removeprefix(IMAGE).lstrip(":@")
            if name in PINNED:
                if tag != PINNED[name]:
                    problems.append(f"{name}: pinned to {PINNED[name]}, but it says '{tag}'")
            elif tag:
                problems.append(f"{name}: types its own tag {tag}. Remove it, or add the file to PINNED")
            else:
                followers[path.parent] = followers.get(path.parent, 0) + 1

    for folder, expected in followers.items():
        name = folder.relative_to(ROOT).as_posix()
        result = run("kubectl", "kustomize", name)
        if result.returncode != 0:
            problems.append(f"{name}: does not render: {result.stderr.strip()}")
            continue
        for image in wrong_images(result.stdout, version):
            problems.append(f"{name}: renders {image}, expected tag {version}. Is lab-api-image under components?")
        found = len(IMAGE_LINE.findall(result.stdout))
        if found < expected:
            problems.append(f"{name}: {expected} lab-api images in its files, {found} rendered. Is a file missing under resources?")
    return problems


def check_bump(version: str, base: str) -> list[str]:
    if run("git", "rev-parse", "--verify", f"{base}^{{commit}}").returncode != 0:
        return [f"git does not know '{base}'"]
    app_changed = run("git", "diff", "--quiet", base, "--", *APP_FILES).returncode != 0
    old = read_version(run("git", "show", f"{base}:{SOURCE}").stdout)
    if app_changed and old == version:
        return [f"lab-api/ changed but the version is still {version}. Raise newTag in {SOURCE}"]
    return []


def main() -> int:
    if not shutil.which("kubectl"):
        print("FAIL kubectl was not found, and this check needs it to render the manifests")
        return 1
    version = read_version((ROOT / SOURCE).read_text(encoding="utf-8"))
    if not version:
        print(f'FAIL {SOURCE}: needs a line like newTag: "0.1.9", with the quotes')
        return 1
    problems = check_manifests(version)
    if len(sys.argv) > 1:
        problems += check_bump(version, sys.argv[1])
    for problem in problems:
        print(f"FAIL {problem}")
    if not problems:
        print(f"OK, everything that follows lab-api is on {version}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())