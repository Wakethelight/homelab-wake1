# lab-api: one line per release (OVERFLOW H6)

Today a release changes the version in seven files. After this it changes one line, and a pull request goes red if anything disagrees with that line.

- **Time:** 1 to 1.5 hours. Steps 1 to 8 are on the PC, steps 9 and 10 are on node2.
- **Cost:** free.
- **You write two pieces:** a `kustomization.yaml` (step 3) and three blanks in a Python function (step 6). Answers are at the bottom.
- **Ships as:** lab-api 0.1.9. The app code changes a little, so it needs its own version. Week 6 now uses 0.1.10 and 0.1.11.
- **Already edited for you:** `docs/week-06.md` and `CLAUDE-CONTEXT.md` describe the new way. Commit them with this build (step 7), not before.

**Tested:** the four `apply.sh` against a real Kubernetes 1.37.0 API server: `pulse`, `ops` and `triage` from 0.1.8 to 0.1.9, `pulse` back again, and `map` as a first install. The check, in eight broken states and on a simulated pull request. The "already published?" step against a real registry. All 70 app tests.

**Not tested:** the workflow on GitHub itself, a full image build, pods starting on your Pis, and the PowerShell lines on Windows.

## Design

The problem: one image, five workloads, and the version typed in seven files. Miss one and an app quietly stays on old code.

| Option | Good | Bad |
|---|---|---|
| A. One small Kustomize folder holds the version. Each app's `kustomization.yaml` includes it | One line. No new tool, because you already use `kubectl apply -k`. Flux reads it as is in Week 10 | The version is no longer visible in the app's own YAML. `kubectl apply -f` on one of those files stops working |
| B. A `VERSION` file, and `apply.sh` fills it in with `sed` | Easy to understand | The YAML in git is not valid until a script has run, so Flux and Headlamp can't use it |
| C. A PowerShell script edits all seven files, and CI checks them | Nothing about deploying changes | Still seven changed files in every PR, and you have to remember the script |

I recommend **A**.

**H6 also said "deploy by image digest". I left that out.** A digest only exists after the image is built, so every release would need a second commit. What you want from a digest is that a version never changes its contents. You get most of that from a simpler rule: the workflow publishes a version once and never overwrites it.

That rule fixes a real gap. Today every merge that touches `lab-api/` pushes over the current tag. A node that has 0.1.8 cached keeps the old code, and a node that pulls it later gets the new code, under the same name.

**Worth an ADR? Yes, a short one.** It touches four apps, the pipeline and Week 10. Use number 0011, because Week 6 has already claimed 0010. The skeleton is in step 7.

### How a release works afterwards

1. Change the code, and change `newTag` in `k8s/lab-api-image/kustomization.yaml`.
2. The PR checks that every app follows that line. Merging builds the image.
3. On node2: `git pull`, then `apply.sh --release` for each app.

**No surprises:** a plain `apply.sh` compares git with what is running. If the lab-api version would change, it stops before it applies anything. So a small fix to one app can't bring an upgrade along unnoticed. If git holds both, the script stops, and you choose: `--release` takes both, or you wait.

## 1. Branch (PC)

From the repo folder:

```powershell
git switch main
git pull
git switch -c lab/lab-api-version
git status --short
```

**Expect:** three files: `CLAUDE-CONTEXT.md`, `docs/week-06.md` and this guide. They come along to the new branch.

## 2. The one line

**Paste.** New file.

**`k8s/lab-api-image/kustomization.yaml`**

```yaml
# The one place the lab-api version lives. A release changes the newTag line and nothing else.
# Read by: the apps that list this folder under components, lab-api.yml, and the version check.
apiVersion: kustomize.config.k8s.io/v1alpha1
kind: Component
images:
  - name: ghcr.io/wakethelight/lab-api
    newTag: "0.1.9"
```

A `Component` is a piece of Kustomize setup that other folders include. This one says: wherever you see the lab-api image, give it this tag. Keep the quotes.

## 3. Point the apps at it

### You write 1: `pulse`

`pulse` is the only app without a `kustomization.yaml`. Fill in the blanks.

- `resources` needs five lines. The old `kubectl apply` line in `k8s/pulse/apply.sh` tells you which files.
- `components` needs one: the path from this folder to the folder in step 2.
- Docs: <https://kubectl.docs.kubernetes.io/references/kustomize/kustomization/components/>

**`k8s/pulse/kustomization.yaml`**

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ____
components:
  - ____
```

### The other three

Add these two lines at the very end of each file, starting at the left edge. If the last line has no line break after it, press Enter first.

**`k8s/ops/kustomization.yaml`**, **`k8s/map/kustomization.yaml`** and **`k8s/triage/kustomization.yaml`**

```yaml
components:
  - ../lab-api-image
```

Leave `k8s/sandbox/kustomization.yaml` alone. That is all it takes to keep the sandbox on 0.1.2.

### Take the tag off five image lines

In each of these files, delete `:0.1.8` from the `image:` line. Leave the indentation as it is.

- `k8s/pulse/lab-api.yaml`
- `k8s/pulse/digest.yaml`
- `k8s/ops/ops-api.yaml`
- `k8s/map/map-api.yaml`
- `k8s/triage/cronjob.yaml`

The line should end like this:

```yaml
image: ghcr.io/wakethelight/lab-api
```

### Check

```powershell
git grep -n "lab-api:0\.1\.8" -- k8s
foreach ($app in "pulse", "ops", "map", "triage", "sandbox") { "== $app"; kubectl kustomize "k8s/$app" | Select-String "image: ghcr.io/wakethelight/lab-api" }
```

**Predict before you run it:** nothing from the first line. Then how many images for each app, and on which version?

**Expect:** two for `pulse` and one each for `ops`, `map` and `triage`, all on 0.1.9. `sandbox` shows one on 0.1.2.

## 4. A plain redeploy never changes the version

**Paste, then explain.** New file.

**`k8s/lab-api-image/guard.sh`**

```bash
#!/usr/bin/env bash
# Stops a plain redeploy from changing the lab-api version. Each app's apply.sh calls it
# from its own folder: bash ../lab-api-image/guard.sh <namespace> [--release]
set -euo pipefail
NS="$1"
FLAG="${2:-}"
IMAGE="ghcr.io/wakethelight/lab-api"
case "$FLAG" in
  ""|--release) ;;
  *) echo "usage: apply.sh [--release]" >&2; exit 2 ;;
esac

# Keep only the lab-api images, once each, on one line. No match is fine.
lab_api_only() { grep -o "${IMAGE}[^ \"]*" | sort -u | paste -sd' ' - || true; }

rendered=$(kubectl kustomize .)
live=$(kubectl -n "$NS" get deploy,cronjob -o jsonpath='{..image}')
wanted=$(lab_api_only <<<"$rendered")
running=$(lab_api_only <<<"$live")

if [ -z "$running" ]; then
  echo "$NS: first install, $wanted"
elif [ "$running" = "$wanted" ]; then
  echo "$NS: no version change, $wanted"
elif [ "$FLAG" = "--release" ]; then
  echo "$NS: releasing $running -> $wanted"
else
  echo "STOPPED, nothing was applied. This would change the lab-api version in $NS:" >&2
  echo "  running: $running" >&2
  echo "  in git:  $wanted" >&2
  echo "If you mean it, run the same command with --release." >&2
  exit 1
fi
```

- Why does it compare with the cluster, and not with the previous commit?
- What does it do on a brand new cluster, and why is that safe?

Now call it from the four `apply.sh` files.

**`k8s/pulse/apply.sh`**: replace the long `kubectl apply -f configmaps.yaml ...` line with these two:

```bash
bash ../lab-api-image/guard.sh pulse "$@"
kubectl apply -k .
```

In the other three, add one line directly above `kubectl apply -k .`:

**`k8s/ops/apply.sh`**

```bash
bash ../lab-api-image/guard.sh ops "$@"
```

**`k8s/map/apply.sh`**

```bash
bash ../lab-api-image/guard.sh map "$@"
```

**`k8s/triage/apply.sh`**

```bash
bash ../lab-api-image/guard.sh triage "$@"
```

`"$@"` passes on whatever you typed after `apply.sh`, so `--release` reaches the guard. `set -e` at the top of each `apply.sh` is what makes a stopped guard stop the deploy.

## 5. The app reads its version

Three small edits.

**`lab-api/app/main.py`**: replace the `app = FastAPI(...)` line. `os` is already imported.

```python
app = FastAPI(title="Lab API", version=os.environ.get("LAB_API_VERSION", "dev"))
```

**`lab-api/Dockerfile`**: add this directly above `EXPOSE 8080`.

```dockerfile
# Set by the workflow from k8s/lab-api-image. Last, so a new version keeps the cached layers.
ARG VERSION=dev
ENV LAB_API_VERSION=$VERSION

```

**`lab-api/tests/test_apps.py`**: add this to `class MainTest`, below `test_healthz`, with the same indentation.

```python
    def test_version_is_not_typed_in_the_code(self):
        # The workflow puts the real one in the image. Outside an image it is "dev".
        self.assertEqual(app.main.app.version, os.environ.get("LAB_API_VERSION", "dev"))
```

## 6. The check, and the workflow

### You write 2: `wrong_images`

**Paste**, then fill in the three blanks in `wrong_images`. It gets the finished YAML of one app and returns every lab-api image that is not on the right version.

- `IMAGE_LINE.findall(rendered)` already gives you full image names, such as `ghcr.io/wakethelight/lab-api:0.1.8`.
- The constant `IMAGE` is the name without a tag.
- An image with no tag at all counts as wrong. Does your comparison catch that?

**`scripts/check_lab_api_version.py`**

```python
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
        if image != ____:
            wrong.append(____)
    return ____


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
```

`PINNED` is the list of files that keep their own version on purpose. If someone bumps the sandbox by accident, the check fails too.

Run it (it needs `kubectl` but no cluster):

```powershell
python scripts\check_lab_api_version.py origin/main
```

**Expect:** `NameError` while a blank is left, then `OK, everything that follows lab-api is on 0.1.9`.

### The workflow

**Paste.** Replace the whole file. What changed: a new `versions` job, `k8s/**` in both path lists, and the image is built only if its version is not published yet.

**`.github/workflows/lab-api.yml`**

```yaml
name: lab-api

# Checks versions and runs the tests on every PR that touches lab-api/ or k8s/. On main it
# publishes the arm64 image to GHCR, once per version: a published version is never rebuilt.
# The version lives in k8s/lab-api-image/kustomization.yaml. Does not touch Azure or the
# cluster: you deploy with each app's apply.sh.

on:
  push:
    branches: [main]
    paths:
      - "lab-api/**"
      - "k8s/**"
      - "scripts/check_lab_api_version.py"
      - ".github/workflows/lab-api.yml"
  pull_request:
    paths:
      - "lab-api/**"
      - "k8s/**"
      - "scripts/check_lab_api_version.py"
      - ".github/workflows/lab-api.yml"
  workflow_dispatch:

permissions:
  contents: read

env:
  IMAGE: ghcr.io/wakethelight/lab-api

jobs:
  versions:
    runs-on: ubuntu-latest
    outputs:
      version: ${{ steps.read.outputs.version }}
    steps:
      - uses: actions/checkout@v6
        with:
          fetch-depth: 2 # the PR's merge commit plus its parents, so HEAD^1 is main
      - name: Do all versions match?
        env:
          BASE: ${{ github.event_name == 'pull_request' && 'HEAD^1' || '' }}
        run: python3 scripts/check_lab_api_version.py $BASE
      - name: Read the version
        id: read
        run: |
          version=$(sed -n 's/^ *newTag: "\(.*\)" *$/\1/p' k8s/lab-api-image/kustomization.yaml)
          echo "version=$version" >> "$GITHUB_OUTPUT"

  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - uses: actions/setup-python@v7
        with:
          python-version: "3.13"
      - name: Install the pinned packages
        working-directory: lab-api
        run: pip install -r requirements.txt
      - name: Unit tests
        working-directory: lab-api
        run: python -m unittest discover -s tests -t . -v

  image:
    needs: [versions, test]
    if: github.event_name != 'pull_request'
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    env:
      VERSION: ${{ needs.versions.outputs.version }}
    steps:
      - uses: actions/checkout@v6
      - uses: docker/setup-buildx-action@v4
      - uses: docker/login-action@v4
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - name: Is this version published already?
        id: tag
        run: |
          : "${VERSION:?the versions job sent no version}"
          if docker buildx imagetools inspect "$IMAGE:$VERSION" > /dev/null; then
            echo "published=true" >> "$GITHUB_OUTPUT"
            echo "::notice::$VERSION is already published, so nothing was built"
          else
            echo "published=false" >> "$GITHUB_OUTPUT"
          fi
      - uses: docker/setup-qemu-action@v4
        if: steps.tag.outputs.published == 'false'
        with:
          platforms: arm64
      - uses: docker/build-push-action@v7
        if: steps.tag.outputs.published == 'false'
        with:
          context: lab-api
          platforms: linux/arm64
          push: true
          build-args: |
            VERSION=${{ env.VERSION }}
          tags: |
            ${{ env.IMAGE }}:${{ env.VERSION }}
            ${{ env.IMAGE }}:sha-${{ github.sha }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
```

- Why does `image` need `versions`, and not only `test`?
- A PR that only changes `k8s/ops/netpol.yaml` now runs this workflow too. What happens in the `image` job after the merge?

### The README

**`k8s/pulse/README.md`**: two edits.

1. In the paragraph that starts with "Both CronJobs post", change `ghcr.io/wakethelight/lab-api:0.1.0` to `ghcr.io/wakethelight/lab-api`.
2. Replace the paragraph under `## Releasing a new image` with:

```markdown
Change code under `lab-api/` and raise `newTag` in `k8s/lab-api-image/kustomization.yaml`. Merge, wait for the `lab-api` workflow, then run `git pull` and `apply.sh --release` for `pulse`, `ops`, `map` and `triage` on node2. A published version is never overwritten.
```

## 7. The ADR, then the pull request

**Paste**, then write your own reasons. If you don't agree with option A, tell me before you go on.

**`docs/adr/0011-lab-api-version.md`**

```markdown
# 0011: Where the lab-api version lives

- Status: accepted
- Date:

## Context

Five workloads in four namespaces share one image. The version was typed in seven files, and a merge without a bump overwrote a published tag. I deploy by hand now and may use Flux from Week 10.

## Options

| Option | Good | Bad |
|---|---|---|
| A. A Kustomize component holds the tag | One line, works with `apply -k` and Flux | The version is not visible in each app's YAML |
| B. A `VERSION` file and `sed` in `apply.sh` | Easy to follow | The YAML in git is not valid on its own |
| C. A script edits every file, CI checks | Deploying does not change | Seven changed files per release |

## Decision

**My pick:**

**Because:**

**What I give up:**

**What would change my mind:**

## Consequences

- A version is published once. A code change without a new version fails the PR.
- `apply.sh` needs `--release` to change the version.
- Version tags, not digests, so I trust that nobody overwrites a tag by hand.
```

Test and commit:

```powershell
cd lab-api
python -m unittest discover -s tests -t .
cd ..
git grep -n --untracked "____" -- k8s scripts
git add k8s/lab-api-image/kustomization.yaml
git add --chmod=+x k8s/lab-api-image/guard.sh
git add k8s/pulse/kustomization.yaml k8s/pulse/apply.sh k8s/pulse/lab-api.yaml k8s/pulse/digest.yaml k8s/pulse/README.md
git add k8s/ops/kustomization.yaml k8s/ops/apply.sh k8s/ops/ops-api.yaml
git add k8s/map/kustomization.yaml k8s/map/apply.sh k8s/map/map-api.yaml
git add k8s/triage/kustomization.yaml k8s/triage/apply.sh k8s/triage/cronjob.yaml
git add lab-api/app/main.py lab-api/Dockerfile lab-api/tests/test_apps.py
git add scripts/check_lab_api_version.py .github/workflows/lab-api.yml
git add docs/lab-api-version-build.md docs/adr/0011-lab-api-version.md docs/week-06.md CLAUDE-CONTEXT.md
git status --short
git commit -m "One line per lab-api release (lab-api 0.1.9)"
git push -u origin lab/lab-api-version
gh pr create --fill
gh pr checks --watch
```

- **Expect:** 70 tests pass. The `git grep` line finds nothing, and `git status` shows no file without a letter in the first column.
- If the tests can't import `fastapi` on your PC, skip them. The PR runs them.
- **Predict:** `versions` and `test` are green, and `image` is skipped.

## 8. Break it on purpose (PC)

### A. The old habit

You forget about all this and type a version in an app's file. In `k8s/map/map-api.yaml`, change the image line to:

```yaml
image: ghcr.io/wakethelight/lab-api:0.1.8
```

**Predict:** which job goes red? Kustomize would still replace this tag with 0.1.9, so why is it worth failing the PR?

```powershell
git add k8s/map/map-api.yaml
git commit -m "Break it: type a version by hand"
git push
gh pr checks --watch
```

**Expect:** `versions` is red. Its log says:

```text
FAIL k8s/map/map-api.yaml: types its own tag 0.1.8. Remove it, or add the file to PINNED
```

If it stays green, your `wrong_images` is not the reason. This message comes from the raw files. To test your function as well, delete the `components` lines from `k8s/ops/kustomization.yaml` and run the check on your PC. **Expect** `FAIL k8s/ops: renders ...`. Then put the lines back:

```powershell
git restore k8s/ops/kustomization.yaml
```

Undo the break, wait for green, and merge:

```powershell
git revert --no-edit HEAD
git push
gh pr checks --watch
gh pr merge --squash --delete-branch
gh run watch
```

In `gh run watch`, pick the `lab-api` run on `main`. In the step "Is this version published already?", an `ERROR: ... not found` line is normal. It means 0.1.9 is new, so it gets built. **Wait for `image` to go green before step 9.**

### B. New code, old version

This one needs the merge first, because it compares with `main`. Nothing is committed.

```powershell
git switch main
git pull
Add-Content lab-api\app\summary.py "# test"
python scripts\check_lab_api_version.py origin/main
git restore lab-api/app/summary.py
```

**Expect:** `FAIL lab-api/ changed but the version is still 0.1.9.` This is the check that stops a published version from meaning two different things.

## 9. Deploy (node2)

Try the plain way first:

```bash
cd ~/homelab-wake1 && git pull   # or wherever your clone is
bash k8s/pulse/apply.sh
```

**Predict:** does it deploy 0.1.9?

**Expect:** no. It stops before it applies anything:

```text
STOPPED, nothing was applied. This would change the lab-api version in pulse:
  running: ghcr.io/wakethelight/lab-api:0.1.8
  in git:  ghcr.io/wakethelight/lab-api:0.1.9
If you mean it, run the same command with --release.
```

Now you mean it:

```bash
for app in pulse ops map triage; do bash k8s/$app/apply.sh --release || break; done
kubectl get deploy,cronjob -A -o wide | grep wakethelight/lab-api
```

**Expect:** each app starts with `releasing ...0.1.8 -> ...0.1.9`. In the list, `lab-api`, `lab-digest`, `ops-api`, `map-api` and `triage` are on 0.1.9, and the sandbox `web` is still on 0.1.2. The Week 4 and 5 ingress demos also show 0.1.2 if they are still running.

Ask the app itself:

```bash
kubectl get --raw /api/v1/namespaces/pulse/services/lab-api:8080/proxy/openapi.json | grep -o '"version":"[^"]*"'
```

**Expect:** `"version":"0.1.9"`. `dev` would mean the workflow did not pass the version to the build.

## 10. A plain redeploy (node2)

```bash
bash k8s/pulse/apply.sh
```

**Expect:** `pulse: no version change`, and then `unchanged` on nearly every line.

## Rolling back

Set `newTag` back to the old version, merge, then `git pull` and `apply.sh --release`. Nothing is rebuilt, because the old version is still published.

**One trap:** the next release needs a number you have never used. If 0.1.10 was bad and you went back to 0.1.9, the fix is 0.1.11. If you use 0.1.10 again, the workflow says "already published", builds nothing, and you deploy the bad one again.

## If something goes wrong

| You see | Likely cause | Do this |
|---|---|---|
| `ImagePullBackOff`, and the image has no tag | Someone ran `kubectl apply -f` on one file. There is no `latest` tag | Run that app's `apply.sh` |
| `ImagePullBackOff` on 0.1.9 | The image was not built yet | Check the `image` job. The old pod keeps serving, and the new one recovers by itself |
| `versions` says `does not render` | A typo in a `kustomization.yaml` | Run `kubectl kustomize k8s/<app>` and read the error |
| `image` fails with `the versions job sent no version`, or `invalid tag "...lab-api:"` | The `versions` job has no `outputs` block, so it never passes the version on. The PR stays green, because `image` only runs on `main` | Compare the top of that job with step 6 |
| `image` is green, but nothing was built | That version is published already | Raise `newTag` |
| `Permission denied` when you run `./k8s/ops/apply.sh` | That file is not marked executable in git | Use `bash k8s/ops/apply.sh` |

## Done when

- [x] A typed version turned your PR red
- [x] A plain `apply.sh` refused to change the version
- [x] Five workloads run 0.1.9, and the sandbox is still on 0.1.2
- [x] ADR 0011 has your own reasons in it
- [ ] The next release changes one line of version (Week 6, Session 3)

## Close out (PC)

You edit `OVERFLOW.md` yourself. Two changes:

- Tick H6.
- In C1, "Bump the version in all four places" becomes "Raise `newTag` in `k8s/lab-api-image/kustomization.yaml`".

Lines for your log, if they fit:

```markdown
- lab-api's version now lives in one line (`k8s/lab-api-image/kustomization.yaml`). A Kustomize component hands it to every app that lists it.
- A tag I can overwrite is not a version. The same name could mean different code on two nodes, so CI now publishes each version once.
- A plain `apply.sh` stops if it would change the version. `--release` says I mean it.
- After a rollback, the fix needs a new number.
```

```powershell
git switch main
git pull
git add OVERFLOW.md docs/learning/learning-week-05.md
git commit -m "Close out H6"
git push
```

If you log this somewhere else, change that path.

---

# Answers

Stop here if you have not tried yet.

## You write 1

**`k8s/pulse/kustomization.yaml`**

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - configmaps.yaml
  - digest-rbac.yaml
  - lab-pulse.yaml
  - lab-api.yaml
  - digest.yaml
components:
  - ../lab-api-image
```

## You write 2

**`scripts/check_lab_api_version.py`**, the function `wrong_images`

```python
def wrong_images(rendered: str, version: str) -> list[str]:
    """Every lab-api image in the rendered YAML that is not exactly IMAGE:version."""
    wrong = []
    for image in IMAGE_LINE.findall(rendered):
        if image != f"{IMAGE}:{version}":
            wrong.append(image)
    return wrong
```

An image without a tag is not equal to `IMAGE:version`, so it is caught without a special case.

## The questions

- **Step 4, why the cluster:** git can move several versions between two deploys. What matters is what your next command changes in the cluster.
- **Step 4, new cluster:** nothing is running, so there is nothing to change by surprise. It prints "first install" and goes on.
- **Step 6, `needs: versions`:** it stops a mismatch from being published, and it is where the job gets the version number.
- **Step 6, the network policy PR:** the version is already published, so the job builds nothing and ends green.
- **Step 8A:** the file would say 0.1.8 while the cluster runs 0.1.9. The next person to read it would believe the file.
