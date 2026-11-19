# Week 2: Azure Policy as Code (and making the lab manual-only)

**Plan slot:** Week 2 of 14 (ROADMAP: starts Mon Nov 23, Thanksgiving week, "go light")
**Budget:** Mon 30-45 min (Kubernetes), then roughly 1 hour on each other weekday. Minimum viable day is still 15 minutes.
**Shells:** bash on `pi-node1` for the Kubernetes session. Windows PowerShell 5.1 for everything else.
**Repo:** `Wakethelight/homelab-wake1`

You're starting early, so keep the **order**, not the weekdays. Everything marked **core** is the week. Everything marked **overflow** is allowed to slide into next week without guilt.

---

## 0. What we're building

By the end of this week you will have:

- **A Kubernetes session behind you (Part K).** Generate YAML instead of copying it, namespaces (create vs use), and jsonpath reps. This becomes a standing Monday slot every week (see `ROADMAP.md`).
- **CI fixed.** Merging to `main` applies **guardrails only**. The `lab` env (hub-spoke + test VM) only applies or destroys when you press a **Run workflow** button (`workflow_dispatch`). The VM can no longer bill you by accident.
- **The VM SSH key wired into CI** as a repo variable, so the lab plan stops failing on `admin_ssh_public_key`.
- **Azure Policy managed in Terraform** in `terraform/envs/guardrails`:
  - a built-in policy assigned (Allowed locations)
  - one **custom** definition written as JSON (deny public network access on storage accounts, as in the ROADMAP)
  - an **initiative** (policy set) bundling three policies, assigned once
  - a staged rollout: **audit first, then enforce**
  - deny tests that prove it works
  - an **exemption with an expiry** for the one resource that must stay public: your Terraform state account
- **Overflow:** a weekly compliance report workflow you write yourself, `lab/hub-spoke` merged and tested against your own policies, and Part F (the ROADMAP's DeployIfNotExists + remediation and the NIST SP 800-53 Rev. 5 audit).

How the Policy pieces fit together:

```text
definition (the rule, JSON)
      │  grouped into
      ▼
initiative / policy set (optional bundle of definitions)
      │  attached to a scope with parameters + enforce on/off
      ▼
assignment ───────────────► compliance results (Compliant / NonCompliant / Exempt)
      ▲
exemption (waiver or mitigated, ideally with an expiry date)
```

Repo changes by end of week:

```text
.github/workflows/
  terraform.yml                  # edited: apply job no longer includes lab
  terraform-lab-dispatch.yml     # NEW: manual plan/apply/destroy for lab
  policy-compliance.yml          # NEW (overflow): weekly compliance report
terraform/
  policies/definitions/
    storage-no-public-network.rules.json        # NEW
    storage-no-public-network.parameters.json   # NEW
  envs/guardrails/
    policy-variables.tf          # NEW
    policy-definitions.tf        # NEW
    policy-assignments.tf        # NEW
    policy-exemptions.tf         # NEW
docs/week-02.md                  # this file
```

### Plan

| Slot | Time | What | Parts |
|---|---|---|---|
| Mon | 30-45 min | **Kubernetes session** on the Pi cluster | K |
| Tue (foundation) | 60 min | CI split, RBAC for policy, SSH key variable | A |
| Wed (policy) | 60 min | Policy concepts, CLI exploration, first assignment in audit mode, read compliance | B, C1, C2 |
| Thu (dev + IaC) | 60 min | Custom definition, initiative, baseline assignment (audit mode) | C3, C4 |
| Fri (integration) | 60 min | Flip to enforce, deny tests, exemption, 15-minute review in `LEARNING.md` | D |
| Overflow | 1-2 hours | Compliance workflow, land `lab/hub-spoke`, then Part F | E, F |

Part G is the wrap-up checklist and notes template.

### The habit this week is built around

In Week 1 you said pulling YAML from the Kubernetes docs was the hard part, and that autocomplete felt like cheating. Same fix for both:

- **Find the doc page, copy the "Example Usage", then change the values.** Everyone does this. The skill is knowing *which page* (see the reference map in Appendix B) and *which arguments to change* (read "Argument Reference").
- **After every block you paste, write one sentence per argument in your notes saying what it does.** If you can't, look it up. That is the learning. Autocomplete is fine; not being able to explain the result is the real problem.

---

## 1. Before you start (10 min)

### Step 1.1: Check your tools and context

```powershell
az account show --query "{name:name, id:id}" -o table
gh auth status
git --version
terraform version
```

**You should see:** your lab subscription (not a work one), `Logged in to github.com`, and versions for git and Terraform.

**Why:** every command this week changes things in whatever subscription `az` is pointed at. Check first.

### Step 1.2: Make sure the Policy resource provider is registered

```powershell
az provider show --namespace Microsoft.PolicyInsights --query registrationState -o tsv
```

**You should see:** `Registered`. If you see `NotRegistered`, run:

```powershell
az provider register --namespace Microsoft.PolicyInsights
```

**Why:** `Microsoft.PolicyInsights` stores compliance results. Without it, assignments work but your compliance queries come back empty and you won't know why.

### Step 1.3: Start from a clean `main`

```powershell
cd <your repo root>
git switch main
git pull
git status
```

**You should see:** `Your branch is up to date with 'origin/main'` and `nothing to commit, working tree clean`.

### Step 1.4: Pi health

The Kubernetes session (Part K) starts with a health check. Skip it here.

---

# Part K: Kubernetes session (Mon, 30-45 min, guided)

**Goal:** stay sharp on `kubectl`, and fix the three things you flagged in Week 1: getting YAML without hunting through the docs, create-vs-use for namespaces, and jsonpath.

**How this works:** do each drill guided once now. Next Monday, start with 10 minutes redoing them from memory (no timer until Week 4). Keep [k8s-reference.md](../k8s-reference.md) open in a tab.

**Time:** warm-up 5, Drill 6 (5), Drill 7 (20), Drill 8 (10). If you're short on time, do the warm-up and Drill 7 steps 1-3 only. That is a complete 30-minute session.

## Warm-up (5 min)

```bash
ssh pi-node1
```

On the node:

```bash
bash ~/pi/scripts/health.sh | grep -A1 -E 'root device|power'
k get nodes
k get pods -A | grep -v -E 'Running|Completed'
k get events -A --sort-by=.lastTimestamp | tail -5
```

**You should see:**
- A root device on `/dev/sda*` and `throttled=0x0`. Anything else on pi-node2 means: photograph the HDMI console before rebooting.
- 3 nodes `Ready`.
- The `grep -v` prints **only the header line**. Any other row is a pod that isn't healthy; run `k describe pod <name>` and read the Events at the bottom first.
- A few recent events, nothing alarming.

**Why:** this is the 60-second routine to run before any drill: nodes, pods, events.

## Drill 6: Namespaces, create vs use (5 min)

**Goal:** never mix these up again.

| I want to... | Command |
|---|---|
| **Create** a namespace | `k create ns w2` |
| **Use** a namespace as my default for every command | `k config set-context --current --namespace=w2` |
| Visit a namespace for **one** command | `k get pods -n w2` |
| Look at **all** namespaces | `k get pods -A` |
| See which one I'm standing in | `k config view --minify \| grep namespace` |

**Do it:**

```bash
k create ns w2
k create deploy probe --image=nginx -n w2     # created IN w2, without switching
k get deploy                                  # "No resources found": you're still in your old default
k get deploy -n w2                            # shows probe
k config set-context --current --namespace=w2
k get deploy                                  # now shows probe, no -n needed
k config view --minify | grep namespace       # namespace: w2
k delete deploy probe
```

**Why:** `create ns` builds the room. `set-context` changes which room you stand in. `-n` is a one-off visit. On the exam, read the task's namespace, switch to it first, and your commands land in the right place. You stay in `w2` for the rest of the session.

## Drill 7: Generate YAML, don't copy it (20 min)

**Goal:** make `kubectl` write the YAML, so the docs are only needed for the few kinds it can't generate.

### What to generate vs what to copy

| Generate with `k ... $do` | Copy from the docs |
|---|---|
| Deployment, Pod (`k run`), Job, CronJob | NetworkPolicy |
| ConfigMap, Secret, ServiceAccount | PersistentVolume / PVC / StorageClass |
| Service (`k expose`), Ingress (`k create ingress`) | Probes, affinity, topology spread (fragments to paste in) |
| Role, RoleBinding, ClusterRole(Binding) | |
| Namespace, ResourceQuota, PodDisruptionBudget | |

If `kubectl` can generate it, generate it. If it can't, use the exact page from the "Pages to bookmark" table in `k8s-reference.md`. When unsure, `k create -h` lists everything it can generate.

### Steps

**1. Generate a Deployment, then add a field you don't remember**

```bash
mkdir -p ~/drills && cd ~/drills
k create deploy api --image=nginx --replicas=2 $do > api.yaml
k explain deploy.spec.template.spec.containers.resources
```

`k explain` shows the field and its sub-fields, offline. You'll see `limits` and `requests`. Now open `nano api.yaml`. The generated container already has a line `resources: {}` (an empty placeholder). **Replace that line** with the block below; a second `resources:` key would be a duplicate:

```yaml
        resources:
          requests:
            cpu: 50m
            memory: 64Mi
          limits:
            memory: 128Mi
```

It sits at the same level as `name:` and `image:`, so keep the 8-space indent. Apply and check:

```bash
k apply -f api.yaml
k get deploy api                         # READY 2/2
k get deploy api -o jsonpath='{.spec.template.spec.containers[0].resources}'; echo
```

**You should see:** the requests and limits you just typed. Remember units have no space: `128Mi`, not `128 Mi`.

**2. Job and CronJob**

```bash
k create job hello --image=busybox $do -- echo hi > job.yaml
k apply -f job.yaml
k logs job/hello                         # hi
k create cronjob tick --image=busybox --schedule="*/5 * * * *" $do -- date > cron.yaml
cat cron.yaml                            # read it; find "schedule:"
k apply -f cron.yaml
k get cronjob
```

**You should see:** `hi`, and a CronJob with SCHEDULE `*/5 * * * *`. Everything after `--` is the container's command.

**3. ConfigMap and Secret, wired in without editing YAML**

```bash
k create cm app-config --from-literal=MODE=lab
k create secret generic app-secret --from-literal=TOKEN=abc123
k set env deploy/api --from=configmap/app-config
k rollout status deploy/api
k exec deploy/api -- printenv MODE       # lab
k get secret app-secret -o jsonpath='{.data.TOKEN}' | base64 -d; echo
```

**You should see:** `lab`, then `abc123`. **Why the last line matters:** a Secret is base64, not encryption. Anyone who can `get` it can read it, which is why RBAC on Secrets matters.

**4. Roll out, then roll back**

```bash
k set image deploy/api nginx=nginx:alpine
k rollout status deploy/api
k rollout history deploy/api
k rollout undo deploy/api
k get deploy api -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

**You should see:** the history with 2+ revisions, and after `undo` the image back to `nginx`. (`nginx=` is the **container name**, which `create deploy` sets to the image name.)

**5. Practice the docs lookup (the part you said is hard)**

Without looking at your Week 1 files, open the Network Policies page from `k8s-reference.md`, find **Default policies**, and copy the deny-all YAML. Then find, in the same way, the PersistentVolume example on the "Configure a Pod to use a PV" page. There is no timer. The goal is to learn where the page lives and what the right heading is called.

**6. Clean up your objects**

```bash
k delete deploy api
k delete job hello
k delete cronjob tick
k delete cm app-config
k delete secret app-secret
```

## Drill 8: jsonpath and custom-columns reps (10 min)

You skipped the jsonpath step in Week 1. Here are three short reps, from easy to harder.

**Rep 1: node names and kubelet versions, one per line**

```bash
k get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}'
```

**You should see:** three lines, like `pi-node1	v1.xx.x+k3s1` (your version string).

**Rep 2: pod and node, in a table (custom-columns)**

```bash
k get pods -A -o custom-columns=POD:.metadata.name,NODE:.spec.nodeName
```

**You should see:** a two-column table. `custom-columns` uses the same dotted paths as jsonpath, without braces, which makes it the easiest place to start.

**Rep 3: every unique image running in the cluster**

```bash
k get pods -A -o jsonpath='{.items[*].spec.containers[*].image}' | tr ' ' '\n' | sort -u
```

**You should see:** a short list of image names (coredns, traefik, metrics-server, local-path-provisioner, and so on).

**Exam style: write the answer to a file**

```bash
k get nodes -o jsonpath='{.items[*].metadata.name}' > ~/drills/node-names.txt
cat ~/drills/node-names.txt
```

### A recipe so you never memorise jsonpath

1. `k get <thing> -o yaml | less`, and find the field you want.
2. The path is every heading above it, joined by dots: `.spec.nodeName`.
3. For a list of objects, start with `{.items[*]...}`. For one object, drop `.items[*]`.
4. Need one line per object? Wrap it in `{range .items[*]}...{"\n"}{end}`.
5. Stuck or in a hurry? Use `custom-columns` with the same dotted paths.

The kubectl Quick Reference page has a jsonpath section you can copy from during the exam.

## Clean up and log it

```bash
k config set-context --current --namespace=default
k delete ns w2
```

Add two lines to `LEARNING.md`: what you did, and what confused you. **Done when** you can say, without looking, the difference between `create ns`, `set-context --namespace`, and `-n`, and you've produced one jsonpath answer from scratch using the recipe.

---

# Part A: Make the lab manual-only (Tue, core)

**Goal:** `lab` never applies on merge, and the CI identity is allowed to manage policy.

## Step A.1: Create a branch

```powershell
git switch -c ci/lab-dispatch-only
```

**Why:** `-c` creates the branch and switches to it in one command. All work happens on a branch; `main` only changes through a PR.

## Step A.2: What your current workflow does

I've read your `terraform.yml`. This is what matters for the change:

| Part of `terraform.yml` | What it does today |
|---|---|
| `on:` | Runs on pull requests and on pushes to `main`, only when `terraform/**` or the workflow file changes |
| `env:` | OIDC login (`ARM_USE_OIDC`, `ARM_USE_AZUREAD`) and your `AZURE_*` repo variables, plus `TF_VAR_subscription_id` and `TF_VAR_budget_alert_emails` |
| job `plan` | A matrix over `[guardrails, lab]`: fmt, init, validate, plan. Runs on PRs **and** on pushes |
| job `apply` | `needs: plan`, only when it is a push to `main`. **Its own matrix is also `[guardrails, lab]`, which is why a merge applies the lab** |
| `init` step | Passes four `-backend-config=` flags built from your `TFSTATE_RG` and `TFSTATE_STORAGE_ACCOUNT` variables, and `key=<env>/terraform.tfstate`. There is no `backend.hcl` in CI |

So the fix is small: **one line** in the `apply` job, plus one new workflow for the manual button.

### Workflow anatomy (the part you said you want to get better at)

A workflow file is a tree. Every file you write this week uses the same few keys:

| Key | What it does | Example from your file |
|---|---|---|
| `on:` | **When** it runs | `pull_request`, `push`, `workflow_dispatch`, `schedule` |
| `permissions:` | What the job's GitHub token may do | `id-token: write` is required for Azure OIDC |
| `env:` | Environment variables for everything below it | `ARM_USE_OIDC: "true"` |
| `jobs:` | A map of jobs, each on its own fresh runner (`runs-on:`) | `plan:` and `apply:` |
| `strategy.matrix` | Run the same job once per value | `env: [guardrails, lab]` |
| `needs:` | Wait for another job first | `needs: plan` |
| `steps:` | The list of things a job does, in order | each item starts with `- ` |
| `uses:` | Run a packaged action | `actions/checkout@v4` |
| `run:` | Run shell commands | `terraform plan` |
| `if:` | Skip unless true | `github.event_name == 'push'` |

Syntax rules that bite:

- **Indentation is the structure.** Use 2 spaces, never tabs.
- `- name:` starts a new list item. Keys inside the item line up under `name`, not under the dash.
- A value starting with `${{` or containing `: ` should be quoted.
- `run: >` is a **folded** block: the lines join into one command. That is how your `init` step stays readable.

## Step A.3: Give the CI identity permission to manage policy

**Do:**

```powershell
$sub  = az account show --query id -o tsv
$spId = az ad sp list --display-name gh-azure-lab --query "[0].id" -o tsv
$spId
az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal --role "Resource Policy Contributor" --scope "/subscriptions/$sub"
```

**You should see:** a GUID printed for `$spId`, then a JSON blob containing `"roleDefinitionName": "Resource Policy Contributor"`.

Verify:

```powershell
az role assignment list --assignee $spId --scope "/subscriptions/$sub" --query "[].roleDefinitionName" -o tsv
```

**You should see:** `Resource Policy Contributor` plus whatever you granted in Week 1 (probably `Contributor`).

**Why:** `Contributor` deliberately **cannot** write anything under `Microsoft.Authorization`, which includes policy definitions, policy assignments and role assignments. Without this step, the first guardrails apply fails with `AuthorizationFailed ... Microsoft.Authorization/policyDefinitions/write`. `Resource Policy Contributor` is the narrow role for exactly this job. Don't use `Owner` for it.

**Careful:** the `--query` property is `id` here (the service principal's object ID), not `appId`. JMESPath is case-sensitive, as you found out in Week 1.

## Step A.4: Create a dedicated SSH key for the lab VM

```powershell
ssh-keygen -t ed25519 -f "$HOME\.ssh\id_ed25519_azvm" -C "azure-lab-vm"
```

Enter a passphrase when prompted (you already run `ssh-agent`), then:

```powershell
ssh-add "$HOME\.ssh\id_ed25519_azvm"
```

**You should see:** two files, `id_ed25519_azvm` (private, never leaves your machine) and `id_ed25519_azvm.pub` (public).

**Why a separate key:** the Pi key stays a Pi key. If the VM key leaks, you rotate one thing. ED25519 works on Azure Linux VMs (generally available since Oct 2024).

**PowerShell 5.1 trap:** do not pass an empty passphrase with `-N ""`. PowerShell strips the quotes and the command breaks. Type the passphrase interactively as above.

## Step A.5: Store the public key as a repo variable

**Do:**

```powershell
(Get-Content "$HOME\.ssh\id_ed25519_azvm.pub" -Raw).Trim() | gh variable set ADMIN_SSH_PUBLIC_KEY --repo Wakethelight/homelab-wake1
gh variable list --repo Wakethelight/homelab-wake1
```

**You should see:** `ADMIN_SSH_PUBLIC_KEY` in the list, with a value that **starts with `ssh-ed25519 AAAA`** and ends with `azure-lab-vm`.

**Why a variable, not a secret:** it's a *public* key; nothing to hide. Variables are visible in the UI, which makes the "only had the middle of the key" mistake from Week 1 easy to spot. Piping into `gh` avoids PowerShell's quote stripping.

## Step A.6: Create the manual lab workflow

Create `.github/workflows/terraform-lab-dispatch.yml`. It reuses your `terraform.yml` pieces exactly (same login variables, same `init` flags), with `key=lab/terraform.tfstate`:

```yaml
name: terraform-lab-dispatch

on:
  workflow_dispatch:
    inputs:
      action:
        description: "What should Terraform do to the lab?"
        type: choice
        required: true
        default: plan
        options:
          - plan
          - apply
          - destroy

permissions:
  id-token: write
  contents: read

# Never run two lab operations at once (the state lock would reject the 2nd anyway).
concurrency:
  group: terraform-lab
  cancel-in-progress: false

env:
  ARM_USE_OIDC: "true"
  ARM_USE_AZUREAD: "true"
  ARM_CLIENT_ID: ${{ vars.AZURE_CLIENT_ID }}
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}
  ARM_SUBSCRIPTION_ID: ${{ vars.AZURE_SUBSCRIPTION_ID }}
  TF_VAR_subscription_id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
  TF_VAR_admin_ssh_public_key: ${{ vars.ADMIN_SSH_PUBLIC_KEY }}

jobs:
  lab:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: terraform/envs/lab
    steps:
      - uses: actions/checkout@v4
      - uses: hashicorp/setup-terraform@v3

      - name: init
        run: >
          terraform init -input=false
          -backend-config="resource_group_name=${{ vars.TFSTATE_RG }}"
          -backend-config="storage_account_name=${{ vars.TFSTATE_STORAGE_ACCOUNT }}"
          -backend-config="container_name=tfstate"
          -backend-config="key=lab/terraform.tfstate"

      - name: validate
        run: terraform validate

      - name: plan
        if: inputs.action != 'destroy'
        run: terraform plan -input=false -out=tfplan

      - name: plan (destroy)
        if: inputs.action == 'destroy'
        run: terraform plan -destroy -input=false -out=tfplan

      - name: apply the saved plan
        if: inputs.action != 'plan' && github.ref == 'refs/heads/main'
        run: terraform apply -input=false tfplan
```

**Why each design choice:**

- `workflow_dispatch` with a `choice` input gives a dropdown on the **Run workflow** button. Nothing runs on push or PR, so merging can't touch the lab.
- Apply and destroy are the same step. The only difference is whether the saved plan was made with `-destroy`. Applying a **saved plan** means you apply exactly what was planned.
- `github.ref == 'refs/heads/main'` is a guard. Your federated credentials only trust `main` and `pull_request`, so a run from another branch would fail at login anyway; this makes the intent explicit.
- Do **not** add an `environment:` key to this job. It changes the OIDC subject to `...:environment:<name>`, which has no federated credential, and you'd get `AADSTS700213` again.
- `TF_VAR_admin_ssh_public_key` is how Terraform reads variables from the environment: `TF_VAR_` plus the variable name. Terraform ignores it until a variable with that name exists (it won't exist on `main` until `lab/hub-spoke` is merged).

## Step A.7: Stop `terraform.yml` from applying `lab`

Open `.github\workflows\terraform.yml` and make **two edits**.

**Edit 1: the `apply` job's matrix.** Find the second `matrix:` block (inside `apply:`) and remove `lab`:

```yaml
  apply:
    needs: plan
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    strategy:
      max-parallel: 1
      matrix:
        env: [guardrails]          # was [guardrails, lab]
```

Leave the `plan` job's matrix as `[guardrails, lab]`. Pull requests and merges still **plan** the lab, which is what you want: you see what would change without changing it.

**Edit 2: give the plan the SSH key.** In the top-level `env:` block, add one line under `TF_VAR_budget_alert_emails`:

```yaml
  TF_VAR_admin_ssh_public_key: ${{ vars.ADMIN_SSH_PUBLIC_KEY }}
```

It is harmless for `guardrails`: Terraform ignores `TF_VAR_` values for variables a config doesn't declare.

Also update the comment at the top of the file so it stays true:

```yaml
#   pull request -> fmt check, init, validate, plan for each env
#   push to main -> same, then apply for guardrails ONLY (lab is manual: terraform-lab-dispatch.yml)
```

**Why:** the old design was "merge to main = apply everything". The new rule is "merge to main = apply guardrails; the lab only changes when a human presses the button".

## Step A.8: Lint the workflow before GitHub sees it

```powershell
winget search actionlint
```

Install the matching package (`winget install <Id>` using the Id from the search), open a new terminal, then:

```powershell
actionlint
```

**You should see:** **no output**. Silence is a pass. A real error looks like:

```text
.github/workflows/terraform-lab-dispatch.yml:12:5: unexpected key "foo" for "workflow" section [syntax-check]
```

(file, line, column, message). Fix the line it names. If winget can't find it, download the release zip from the `rhysd/actionlint` GitHub releases page, then run `Get-ChildItem -Recurse -File | Unblock-File` on the extracted folder.

**Why:** this catches the "broke the workflow due to some syntax" class of problem on your machine, in seconds, instead of in a failed PR run. VS Code's "Unable to resolve action" warnings are not this; ignore them.

## Step A.9: Commit, push, PR

```powershell
git add .github/workflows
git status
git commit -m "ci: lab apply/destroy is manual (workflow_dispatch); guardrails still apply on merge"
git push -u origin ci/lab-dispatch-only
gh pr create --fill
gh pr checks --watch
```

**Decoder for the two commands you said made little sense:**

- `gh pr create --fill`: opens a PR using your **commit message** as the PR title and body, instead of asking you questions. With one commit, title = the commit subject. Use `gh pr create` (no flag) when you want to write a longer description.
- `gh pr checks --watch`: prints the PR's CI checks and **keeps refreshing until they finish**. It exits when all checks are done, so it works like "wait for CI". Without `--watch` you get a single snapshot.

**You should see:** the checks table updating until every row shows `pass` (checkov may show a soft-fail annotation; that's expected).

Merge, then get back to `main`:

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
```

**Why `--squash`:** the PR's commits become one commit on `main`, which keeps history readable.

## Step A.10: Press the button

The **Run workflow** button only exists once the workflow file is on `main` (the default branch). That is why you merged first.

```powershell
gh workflow list
gh workflow run terraform-lab-dispatch.yml --ref main -f action=plan
gh run list --workflow terraform-lab-dispatch.yml --limit 1
gh run watch
```

Choose the run `gh run watch` offers. You can also use **Actions → terraform-lab-dispatch → Run workflow** in the browser.

**You should see:** init, validate and plan succeed, and **"apply the saved plan" shows as skipped** (grey). Because you destroyed the lab in Week 1, the plan on `main` should say `1 to add` (the `rg-lab-net` resource group), and you do **not** apply it.

**Tuesday is done when:** the dispatch plan run is green and `terraform.yml`'s lab apply is gone.

---

# Part B: Azure Policy, the parts (Wed, 20 min of reading + exploring)

## The model in one table

| Piece | What it is | Written as |
|---|---|---|
| **Definition** | One rule: `if` (condition) `then` (effect) | JSON |
| **Initiative** (policy set) | A bundle of definitions assigned together | JSON/Terraform |
| **Assignment** | Definition or initiative + a **scope** + parameter values + `enforce` | Terraform resource |
| **Exemption** | "This scope is excused from this assignment", with a category and an optional expiry | Terraform resource |
| **Scope** | Management group, subscription, resource group, or a single resource | in the assignment |

## Effects (the `then`)

| Effect | Does what |
|---|---|
| `Deny` | Blocks the create/update request |
| `Audit` | Allows it, marks it non-compliant |
| `AuditIfNotExists` | Non-compliant if a *related* resource is missing (e.g. no diagnostic setting) |
| `Modify` | Edits the request (add/change tags, etc.). Needs a managed identity and a role |
| `DeployIfNotExists` | Deploys a related resource if it's missing. Needs a managed identity and a role |
| `Disabled` | Rule off |

Evaluation order: `Disabled`, then `Modify`/`Append`, then `Deny`, then `Audit`.

## Two behaviours to know before you start

1. **`enforce = false` (enforcement mode `DoNotEnforce`)** evaluates and *reports* compliance but **blocks nothing**. It's the "dry run" mode. We use it as the audit stage of every rollout.
2. **Policy only judges creates and updates at request time, plus scheduled scans.** Existing resources are not blocked retroactively, only reported. A new assignment takes **a few minutes up to ~30 minutes** to start applying, and a full evaluation scan can take longer.

> **Mental model for work:** what you build this week (definitions, initiatives, assignment scopes, enforcement modes, exemptions with expiry) is the same machinery used at management-group scope with built-in regulatory initiatives. The only difference is scope and scale.

## Step B.1: Explore built-in policies from the CLI

```powershell
az policy definition list --query "length([?policyType=='BuiltIn'])"
```

**You should see:** a number in the low thousands.

```powershell
az policy definition list --query "[?displayName=='Allowed locations'].{name:name, display:displayName, type:policyType}" -o table
```

**You should see:** one row, type `BuiltIn`, with a GUID in `Name`.

Now read its rule:

```powershell
$id = az policy definition list --query "[?displayName=='Allowed locations'].name | [0]" -o tsv
az policy definition show --name $id --query "{params:parameters, rule:policyRule}" -o json
```

**You should see:**

- `params` has `listOfAllowedLocations` (type `Array`) and the effect.
- `rule` has an `if` with `allOf` conditions on `location` (using `notIn`, and excluding `global`) and a `then` with `"effect": "deny"`.

**Why:** you will write your own definition on Thursday. Reading three or four built-ins first shows you the shape: `if` → `field` + operator (`equals`, `notIn`, `exists`...) → `then.effect`. `field` names are either basics (`type`, `location`, `tags['x']`) or **aliases** (like `Microsoft.Storage/storageAccounts/publicNetworkAccess`).

Browse the same thing on GitHub: the `Azure/azure-policy` repo, folder `built-in-policies/policyDefinitions`. Search it for a display name or GUID.

## Step B.2: Check what you already have (decides your settings)

You need three facts for Terraform: your regions, whether resource groups carry tags, and what Terraform sets by default.

```powershell
az group list --query "[].{name:name, location:location, tags:tags}" -o json
```

**Write down:**

- Every `location` in use. These go in `allowed_locations`. If `rg-lab-tfstate` is in `eastus` and the lab is in `eastus2`, allow both.
- Which tag, if any, your resource groups already carry. If they all have `project` or `environment`, use *that* name as `required_tag_name`. If none have tags, expect the audit to flag them (that's fine; that's what the audit is for).

See what your Terraform declares:

```powershell
Get-ChildItem terraform -Recurse -Filter *.tf | Select-String -Pattern 'azurerm_resource_group"|azurerm_storage_account"|tags'
```

---

# Part C: Build it in Terraform (Wed and Thu, core)

Pattern for every PR this week: **branch → edit → push → PR → read the plan → merge → watch apply → verify with `az`.** The guardrails apply is automatic on merge, so read the PR plan carefully.

## C1: First assignment, audit mode (Wed, about 40 min)

### Step C1.1: Branch

```powershell
git switch -c policy/allowed-locations
```

### Step C1.2: The subscription data source already exists

`terraform/envs/guardrails/main.tf` already declares `data "azurerm_subscription" "current" {}` for the budget. The new files reuse it, so **do not declare it again** (a duplicate breaks `terraform validate`).

### Step C1.3: Create `terraform/envs/guardrails/policy-variables.tf`

```hcl
variable "allowed_locations" {
  type        = list(string)
  description = "Azure regions resources may be created in."
  default     = ["eastus", "eastus2"] # <- set to the regions you wrote down in Step B.2
}

variable "required_tag_name" {
  type        = string
  description = "Tag every resource group must carry."
  default     = "project" # <- or the tag your groups already use
}

variable "policy_enforce" {
  type        = bool
  description = "false = report only (DoNotEnforce). true = actually block."
  default     = false
}
```

**Why one `policy_enforce` switch:** the whole rollout (audit, then enforce) becomes a one-line PR. That's also the quick rollback.

### Step C1.4: Create `terraform/envs/guardrails/policy-definitions.tf`

```hcl
# data.azurerm_subscription.current is already declared in main.tf, so it is not repeated here.

# Built-in definitions, looked up by display name so no GUIDs are hard-coded.
data "azurerm_policy_definition_built_in" "allowed_locations" {
  display_name = "Allowed locations"
}
```

### Step C1.5: Create `terraform/envs/guardrails/policy-assignments.tf`

```hcl
resource "azurerm_subscription_policy_assignment" "allowed_locations" {
  name                 = "lab-allowed-locations"
  display_name         = "lab: allowed locations"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = data.azurerm_policy_definition_built_in.allowed_locations.id
  enforce              = var.policy_enforce

  parameters = jsonencode({
    listOfAllowedLocations = { value = var.allowed_locations }
  })

  non_compliance_message {
    content = "Lab policy: create resources only in ${join(", ", var.allowed_locations)}."
  }
}
```

**Argument by argument:**

- `name`: the ID. It's permanent; changing it destroys and recreates the assignment.
- `subscription_id`: the **scope**. Note this resource takes the full `/subscriptions/...` string, which is what `data.azurerm_subscription.current.id` returns. (`.subscription_id` would be wrong here.)
- `policy_definition_id`: which rule. Comes from the data source.
- `enforce`: `false` means report-only.
- `parameters`: a JSON **string** (hence `jsonencode`). Keys are the definition's parameter names; each value is wrapped in `{ value = ... }`.
- `non_compliance_message`: the text a person sees when they get denied. Write it for the person who hits it at 5 pm.

### Step C1.6: Format, validate, PR

```powershell
terraform -chdir=terraform/envs/guardrails fmt
git add terraform
git commit -m "policy: assign Allowed locations in audit mode"
git push -u origin policy/allowed-locations
gh pr create --fill
gh pr checks --watch
```

Open the PR's plan output.

**You should see:** `Plan: 1 to add, 0 to change, 0 to destroy.` for guardrails. For lab you should see the same as before.

If you see `AuthorizationFailed` here, check Step A.3.

Merge:

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
gh run list --limit 2
```

**You should see:** a `terraform` run on `main` for the merge commit, applying **guardrails only**.

### Step C1.7: Verify the assignment exists

```powershell
az policy assignment list --query "[].{name:name, enforce:enforcementMode}" -o table
```

**You should see:** `lab-allowed-locations` with `DoNotEnforce`.

---

## C2: Read the compliance results (Wed or Thu, 20 min)

Evaluation isn't instant. Ask for a scan, then wait.

```powershell
az policy state trigger-scan --no-wait
```

Wait **10 to 15 minutes** (go do the custom definition in C3 meanwhile), then:

```powershell
az policy state summarize --query "policyAssignments[].{assignment:policyAssignmentId, nonCompliantResources:results.nonCompliantResources}" -o table
az policy state list --filter "complianceState eq 'NonCompliant'" --query "[].{resource:resourceId, assignment:policyAssignmentName}" -o table
```

**You should see:** a row for `lab-allowed-locations` in the summary. The list is empty if everything you own is in an allowed region. That is the good outcome. If it lists a resource, that resource is in a region you didn't allow: either add the region to `allowed_locations` or accept that policy found something real.

Portal view of the same data: **Policy → Compliance**.

**Why audit first:** if you had gone straight to `Deny`, the first you'd hear of a problem is a failed `terraform apply`. Audit first turns "surprise outage" into "a list I can fix at my own pace".

---

## C3: A custom definition written as JSON (Thu)

This is the ROADMAP's custom definition: **deny public network access on storage accounts.**

### Step C3.1: Branch

```powershell
git switch -c policy/custom-storage
```

### Step C3.2: Discover the alias you need

Custom rules reference **aliases**. Here is how to find one instead of guessing:

```powershell
az provider show --namespace Microsoft.Storage --expand "resourceTypes/aliases" --query "resourceTypes[?resourceType=='storageAccounts'].aliases[].name" -o tsv | Select-String "publicNetworkAccess"
```

**You should see:** `Microsoft.Storage/storageAccounts/publicNetworkAccess`.

**Why:** the alias is the policy-world name for a resource property. This command is how you find the right one for any property.

### Step C3.3: Create the rule file

Create `terraform/policies/definitions/storage-no-public-network.rules.json`:

```json
{
  "if": {
    "allOf": [
      {
        "field": "type",
        "equals": "Microsoft.Storage/storageAccounts"
      },
      {
        "field": "Microsoft.Storage/storageAccounts/publicNetworkAccess",
        "notEquals": "Disabled"
      }
    ]
  },
  "then": {
    "effect": "[parameters('effect')]"
  }
}
```

**Reading it aloud:** *if* the resource is a storage account *and* its public network access is anything other than `Disabled`, *then* apply whatever effect the parameter says.

### Step C3.4: Create the parameters file

Create `terraform/policies/definitions/storage-no-public-network.parameters.json`:

```json
{
  "effect": {
    "type": "String",
    "metadata": {
      "displayName": "Effect",
      "description": "Audit reports, Deny blocks, Disabled turns the rule off."
    },
    "allowedValues": ["Audit", "Deny", "Disabled"],
    "defaultValue": "Deny"
  }
}
```

Check both files are valid JSON before Terraform sees them:

```powershell
Get-Content terraform\policies\definitions\storage-no-public-network.rules.json -Raw | ConvertFrom-Json | Out-Null
Get-Content terraform\policies\definitions\storage-no-public-network.parameters.json -Raw | ConvertFrom-Json | Out-Null
```

**You should see:** no output. A parse error prints a message with a position.

### Step C3.5: Add the definition to `policy-definitions.tf`

Append:

```hcl
resource "azurerm_policy_definition" "storage_no_public_network" {
  name         = "lab-storage-no-public-network"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "lab: Storage accounts must disable public network access"
  description  = "Denies (or audits) storage accounts that allow public network access."
  metadata     = jsonencode({ category = "Storage", version = "1.0.0" })

  policy_rule = file("${path.module}/../../policies/definitions/storage-no-public-network.rules.json")
  parameters  = file("${path.module}/../../policies/definitions/storage-no-public-network.parameters.json")
}
```

**Argument notes:**

- `mode = "Indexed"`: the rule only evaluates resource types that support tags and location. Use `"All"` for resource groups and subscriptions. Storage accounts are fine with `Indexed`.
- `file(...)` reads the JSON from disk. This is the "policy as code" part: rules are reviewable files in git, not blobs inside HCL.
- `${path.module}/../../policies/...` walks from `terraform/envs/guardrails` up to `terraform/policies`.

**Heads-up about your own state account.** `stlabtfstate...` has shared keys off and public blob access off (you built it carefully), but its **public network access is on**, and it has to stay on: GitHub-hosted runners reach it over the internet. So the audit will flag it, and once the rule is enforced, **any update to it (even a tag change) will be denied**. That is a legitimate exception, and it is exactly what Part D.3 (exemption) is for. Terraform doesn't manage that account, and reading and writing state blobs is data-plane traffic that policy never evaluates, so CI keeps working.

This also sets up Week 3: a storage account **with a private endpoint** can set public network access to `Disabled` and satisfies this rule.

Format, commit, and hold the PR until you have also done C4 (it's one logical change), or open it now and add C4 later. The plan for this step alone is `1 to add`.

---

## C4: An initiative and the baseline assignment (Thu)

An **initiative** bundles definitions so you assign, parameterise and report on them as one unit. We bundle three:

| Reference ID | Definition | Source |
|---|---|---|
| `requireTagOnRg` | Require a tag on resource groups | built-in |
| `storageNoPublicNetwork` | lab: Storage accounts must disable public network access | your custom one |
| `storageSecureTransfer` | Secure transfer to storage accounts should be enabled | built-in |

### Step C4.1: Check the built-in display names exist

```powershell
az policy definition list --query "[?displayName=='Require a tag on resource groups' || displayName=='Secure transfer to storage accounts should be enabled'].{name:name, display:displayName}" -o table
```

**You should see:** both display names, one row each. If one is missing, search by a fragment (`--query "[?contains(displayName,'Require a tag')].displayName"`) and fix the exact text in the Terraform below. Microsoft occasionally renames built-ins.

### Step C4.2: Add the built-in lookups to `policy-definitions.tf`

```hcl
data "azurerm_policy_definition_built_in" "require_tag_rg" {
  display_name = "Require a tag on resource groups"
}

data "azurerm_policy_definition_built_in" "storage_secure_transfer" {
  display_name = "Secure transfer to storage accounts should be enabled"
}
```

### Step C4.3: Add the initiative to `policy-definitions.tf`

```hcl
resource "azurerm_policy_set_definition" "lab_baseline" {
  name         = "lab-baseline"
  policy_type  = "Custom"
  display_name = "lab: baseline guardrails"
  description  = "Tag hygiene and storage hardening for the lab subscription."
  metadata     = jsonencode({ category = "Lab", version = "1.0.0" })

  # Parameters of the initiative itself.
  parameters = jsonencode({
    requiredTagName = {
      type     = "String"
      metadata = { displayName = "Required tag name" }
    }
  })

  policy_definition_reference {
    reference_id         = "requireTagOnRg"
    policy_definition_id = data.azurerm_policy_definition_built_in.require_tag_rg.id
    parameter_values = jsonencode({
      tagName = { value = "[parameters('requiredTagName')]" }
    })
  }

  policy_definition_reference {
    reference_id         = "storageNoPublicNetwork"
    policy_definition_id = azurerm_policy_definition.storage_no_public_network.id
  }

  policy_definition_reference {
    reference_id         = "storageSecureTransfer"
    policy_definition_id = data.azurerm_policy_definition_built_in.storage_secure_transfer.id
    parameter_values = jsonencode({
      effect = { value = "Deny" }
    })
  }
}
```

**The one tricky bit:** `"[parameters('requiredTagName')]"` is **not** a Terraform expression. It's a literal string that Azure resolves, meaning "pass the initiative's parameter down to this member policy's `tagName` parameter". Leave the quotes and brackets exactly as written.

Why `Deny` on secure transfer: that built-in defaults to `Audit`. Setting the parameter shows you how to override a member policy's effect from the initiative. The custom definition keeps its own default of `Deny`.

### Step C4.4: Assign the initiative in `policy-assignments.tf`

Append:

```hcl
resource "azurerm_subscription_policy_assignment" "lab_baseline" {
  name                 = "lab-baseline"
  display_name         = "lab: baseline guardrails"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = azurerm_policy_set_definition.lab_baseline.id
  enforce              = var.policy_enforce

  parameters = jsonencode({
    requiredTagName = { value = var.required_tag_name }
  })

  non_compliance_message {
    content = "Lab baseline: resource groups need a '${var.required_tag_name}' tag; storage accounts must disable public network access and require HTTPS."
  }
}
```

### Step C4.5: PR and merge

```powershell
terraform -chdir=terraform/envs/guardrails fmt
git add terraform
git commit -m "policy: custom storage definition + lab-baseline initiative (audit mode)"
git push -u origin policy/custom-storage
gh pr create --fill
gh pr checks --watch
```

**You should see in the plan:** `Plan: 3 to add` (custom definition, initiative, assignment) if you do C3 and C4 in one PR. Your `policy-assignments.tf` and the earlier allowed-locations assignment are already merged.

Merge and verify:

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
az policy set-definition list --query "[?policyType=='Custom'].{name:name, display:displayName}" -o table
az policy assignment list --query "[].{name:name, enforce:enforcementMode}" -o table
```

**You should see:** `lab-baseline` as a custom initiative, and two assignments, both `DoNotEnforce`.

Trigger a scan and wait 10 to 15 minutes, then list non-compliance as in C2:

```powershell
az policy state trigger-scan --no-wait
```

**What you should see:**

- `rg-lab-tfstate` non-compliant on `requireTagOnRg`. You created it with `az group create` and no tags.
- Your state storage account non-compliant on `storageNoPublicNetwork`. That's the expected, legitimate finding.
- Your lab resource groups (`rg-lab-net`) **compliant**, because `main.tf` already tags them with `local.tags` (`project`, `env`, `owner`).

### Step C4.6: Fix what the audit found

Tag the state resource group. This doesn't touch Terraform state or the backend:

```powershell
az group update --name rg-lab-tfstate --set tags.project=azure-lab
```

If you changed `required_tag_name` away from `project`, use your own tag name.

**Do not** disable public network access on the state account. CI would lose its backend. Part D.3 documents that decision as an exemption with an expiry instead.

Find tagging gaps in **your Terraform code** before enforce day:

```powershell
Get-ChildItem terraform -Recurse -Filter *.tf | Select-String -Pattern 'azurerm_resource_group"'
```

Every resource group Terraform creates needs `tags = local.tags` (or an equivalent). And for any future `azurerm_storage_account`, set:

```hcl
  public_network_access_enabled = false
```

---

# Part D: Enforce, prove it, exempt (Fri, core)

## Step D.1: Turn enforcement on

```powershell
git switch -c policy/enforce
```

In `policy-variables.tf`, change:

```hcl
variable "policy_enforce" {
  type        = bool
  description = "false = report only (DoNotEnforce). true = actually block."
  default     = true
}
```

Commit, push, PR, merge (same loop as before):

```powershell
git add terraform
git commit -m "policy: enforce lab guardrails"
git push -u origin policy/enforce
gh pr create --fill
gh pr checks --watch
gh pr merge --squash --delete-branch
git switch main
git pull
```

**You should see in the plan:** `2 to change` (both assignments flip enforcement mode), nothing else.

Verify and **wait ~15 to 30 minutes** before testing:

```powershell
az policy assignment list --query "[].{name:name, enforce:enforcementMode}" -o table
```

**You should see:** both assignments `Default` (that is enforcing; `DoNotEnforce` is the off state).

## Step D.2: Deny tests

Use a region that is **not** in your `allowed_locations` where I say `westeurope`.

```powershell
az group create --name rg-policy-test --location eastus --tags project=policy-test
```

**You should see:** the group created. It has the tag and is in an allowed region.

**Test 1: untagged resource group is denied**

```powershell
az group create --name rg-policy-untagged --location eastus
```

**You should see:** an error containing `RequestDisallowedByPolicy` and your non-compliance message ("Lab baseline: resource groups need a 'project' tag..."). Its exact shape varies a little by CLI version.

**Test 2: wrong region is denied**

```powershell
$name = "stpolicytest" + (Get-Random -Maximum 99999)
az storage account create --name $name --resource-group rg-policy-test --location westeurope --sku Standard_LRS --public-network-access Disabled
```

**You should see:** `RequestDisallowedByPolicy` naming `lab-allowed-locations` and the message "Lab policy: create resources only in eastus, eastus2."

**Test 3: public network access is denied**

```powershell
az storage account create --name $name --resource-group rg-policy-test --location eastus --sku Standard_LRS --public-network-access Enabled
```

**You should see:** `RequestDisallowedByPolicy` for the baseline assignment, naming your custom `lab-storage-no-public-network`.

**Test 4: the compliant version succeeds (never skip the positive test)**

```powershell
az storage account create --name $name --resource-group rg-policy-test --location eastus --sku Standard_LRS --public-network-access Disabled
```

**You should see:** the account created.

Clean up:

```powershell
az group delete --name rg-policy-test --yes --no-wait
```

**If a deny test succeeds when it shouldn't:** the assignment hasn't propagated yet. Wait 10 minutes and retry. If it still succeeds, check `enforcementMode`, then your region list, then see Troubleshooting.

**Why the positive test matters:** a policy that blocks everything also "passes" every deny test. Always prove the allowed path still works.

## Step D.3: Exempt the state account (and why exemptions are debt)

Your state account has to stay publicly reachable for now, so it will fail `storageNoPublicNetwork` forever, and once enforcement is on, you couldn't even change its tags. This is what exemptions are for: **a recorded, justified exception that expires.**

### Step D.3.1: Pass the account's name in without hard-coding it

This repo is public, so keep the real storage account name out of the code. Your CI already has `TFSTATE_RG` and `TFSTATE_STORAGE_ACCOUNT` variables; reuse them.

Add to `policy-variables.tf`:

```hcl
variable "tfstate_resource_group" {
  type        = string
  description = "Resource group holding the Terraform state storage account."
}

variable "tfstate_storage_account" {
  type        = string
  description = "Name of the Terraform state storage account."
}
```

Add two lines to the top-level `env:` block in `.github/workflows/terraform.yml`:

```yaml
  TF_VAR_tfstate_resource_group: ${{ vars.TFSTATE_RG }}
  TF_VAR_tfstate_storage_account: ${{ vars.TFSTATE_STORAGE_ACCOUNT }}
```

For local runs, add the same two values to your (git-ignored) `terraform/envs/guardrails/terraform.tfvars`.

### Step D.3.2: Create `policy-exemptions.tf`

```hcl
data "azurerm_storage_account" "tfstate" {
  name                = var.tfstate_storage_account
  resource_group_name = var.tfstate_resource_group
}

resource "azurerm_resource_policy_exemption" "tfstate_public_network" {
  name                            = "tfstate-public-network-waiver"
  resource_id                     = data.azurerm_storage_account.tfstate.id
  policy_assignment_id            = azurerm_subscription_policy_assignment.lab_baseline.id
  policy_definition_reference_ids = ["storageNoPublicNetwork"]
  exemption_category              = "Waiver"
  display_name                    = "State storage must stay reachable from GitHub-hosted runners"
  description                     = "Revisit when CI can reach state privately (self-hosted runner or private endpoint)."
  expires_on                      = "2027-03-01T00:00:00Z"
}
```

Branch (`policy/exemption`), PR, merge as before. The guardrails plan should show `1 to add`.

Scan, wait 10 to 15 minutes, and look:

```powershell
az policy state trigger-scan --no-wait
az policy state list --filter "complianceState eq 'Exempt'" --query "[].{resource:resourceId, assignment:policyAssignmentName}" -o table
```

**You should see:** the state storage account listed as **Exempt** for the baseline assignment, no longer NonCompliant.

**Argument notes:**

- `policy_definition_reference_ids` narrows the waiver to **one member** of the initiative. The tag and secure-transfer rules still apply to that account. Leave it out and the whole initiative is waived, which is almost never what you want.
- `exemption_category`: `Waiver` = "we accept this risk". `Mitigated` = "the intent is met another way".
- `expires_on`: when the exemption lapses. After that date the account shows as non-compliant again. **An exemption without an expiry is a permanent hole nobody remembers.** Put the date in your calendar.

**Compare the two tools:**

| Tool | Use when |
|---|---|
| `not_scopes` on the assignment | a whole scope should never be judged by this assignment |
| exemption (`Waiver` / `Mitigated`) | a specific exception that should be recorded, justified and expire |

---

# Part E: Reporting and landing the hub-spoke lab (overflow)

## E1: A weekly compliance report workflow (you write this one)

This is practice for the workflow-writing skill you want. Build it in small steps.

```powershell
git switch -c ci/policy-compliance
```

Create `.github/workflows/policy-compliance.yml`:

```yaml
name: policy-compliance

on:
  workflow_dispatch:
  schedule:
    - cron: "17 12 * * 1"   # Mondays, 12:17 UTC

permissions:
  id-token: write
  contents: read

jobs:
  report:
    runs-on: ubuntu-latest
    steps:
      - uses: azure/login@v2
        with:
          client-id: ${{ vars.AZURE_CLIENT_ID }}          # <- match your variable names
          tenant-id: ${{ vars.AZURE_TENANT_ID }}
          subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}

      - name: Compliance by assignment
        run: >
          az policy state summarize
          --query "policyAssignments[].{assignment:policyAssignmentId, nonCompliant:results.nonCompliantResources}"
          -o table

      - name: Non-compliant resources
        run: >
          az policy state list
          --filter "complianceState eq 'NonCompliant'"
          --query "[].{resource:resourceId, assignment:policyAssignmentName}"
          -o table
```

**Read it back to yourself:**

- `schedule` runs on the default branch only, so its OIDC subject is `ref:refs/heads/main`, and your existing federated credential already matches. A `workflow_dispatch` run on `main` does too.
- `azure/login@v2` exchanges the GitHub OIDC token for an Azure session. No client secret exists anywhere.
- `run: >` is a **folded** block: the lines are joined into one command. This avoids quote problems with the `--query` strings.
- Reading compliance needs policy-insights permissions. `Resource Policy Contributor` (Step A.3) includes them.

Lint, commit, PR, merge:

```powershell
actionlint
git add .github/workflows
git commit -m "ci: weekly policy compliance report"
git push -u origin ci/policy-compliance
gh pr create --fill
gh pr checks --watch
gh pr merge --squash --delete-branch
git switch main
git pull
```

Run it once by hand:

```powershell
gh workflow run policy-compliance.yml --ref main
gh run watch
gh run view --log
```

**You should see:** a successful login and two tables in the log (they may be short or empty if you're compliant).

## E2: Land `lab/hub-spoke` safely

**What changed since you parked it:** merging to `main` no longer applies the lab. You can merge the code and *then* choose when to run it.

### Step E2.1: Bring the branch up to date

```powershell
git switch lab/hub-spoke
git fetch origin
git merge origin/main
```

**You should see:** a merge commit, or `Already up to date`. If Git reports a conflict, run `git status`, open each listed file, resolve the `<<<<<<<` markers, then `git add` and `git commit`. Conflicts here should be rare since this week touched workflows and guardrails only.

### Step E2.2: Make the SSH variable un-foolable

On this branch, `terraform/envs/lab/vm.tf` declares `admin_ssh_public_key`. Replace that `variable` block with:

```hcl
variable "admin_ssh_public_key" {
  type        = string
  description = "Full public key line, for example: ssh-ed25519 AAAA... comment"

  validation {
    condition     = can(regex("^ssh-(ed25519|rsa) AAAA", trimspace(var.admin_ssh_public_key)))
    error_message = "Use the whole .pub line, starting with ssh-ed25519 or ssh-rsa. A bare AAAA... fragment will not work."
  }
}
```

And in the same file, change the VM's key line to:

```hcl
    public_key = trimspace(var.admin_ssh_public_key)
```

**Why:** this turns last week's cryptic "placeholder fails to decode" error into a plain-English message at plan time, and `trimspace` removes any stray newline from piping.

### Step E2.3: Check the tags

`main.tf` already applies `local.tags` (`project`, `env`, `owner`) to `rg-lab-net`, and `vm.tf` uses `tags = local.tags`. So the baseline's tag rule is already satisfied. Confirm `network.tf` doesn't create another resource group without tags:

```powershell
Select-String -Path terraform\envs\lab\*.tf -Pattern 'azurerm_resource_group"'
```

**You should see:** only the one in `main.tf`. The lab creates no storage account, so the storage rule doesn't apply to it.

### Step E2.4: PR it

```powershell
terraform -chdir=terraform/envs/lab fmt
git add terraform
git commit -m "lab: admin_ssh_public_key validation, tags on lab resource groups"
git push
gh pr create --fill
gh pr checks --watch
```

**You should see:** the lab **plan** in the PR checks, now with the key supplied from the repo variable. It shows the hub-spoke network and VM as `to add`.

Merge:

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
gh run list --limit 3
```

**The moment of truth:** open the `terraform` run for that merge. It should apply **guardrails only** (no changes), and there should be **no lab apply**. Check `az vm list -d -o table` to confirm no VM exists.

### Step E2.5: Plan, apply, verify, destroy, with the button

```powershell
gh workflow run terraform-lab-dispatch.yml --ref main -f action=plan
gh run watch
```

Read the plan in the log. Then:

```powershell
gh workflow run terraform-lab-dispatch.yml --ref main -f action=apply
gh run watch
```

**Two possible outcomes, both good for learning:**

1. **Apply succeeds.** Verify:

   ```powershell
   az vm list -d --query "[].{name:name, state:powerState, rg:resourceGroup}" -o table
   az group list --query "[].{name:name, tags:tags}" -o table
   ```

   **You should see:** the VM running and your lab groups tagged.

2. **Apply fails with `RequestDisallowedByPolicy`.** Your policies just caught your own code. Read which assignment and which resource, then fix the Terraform (usually a missing tag or the wrong region), PR it, and dispatch again. This is the whole point of the exercise.

When you're done looking, **destroy it the same day**:

```powershell
gh workflow run terraform-lab-dispatch.yml --ref main -f action=destroy
gh run watch
az vm list -d -o table
az group list -o table
```

**You should see:** an empty VM list and only your permanent groups (`rg-lab-tfstate`, plus Azure-created ones like `NetworkWatcherRG`).

---

# Part F: ROADMAP extras: DeployIfNotExists + remediation, and the NIST audit (overflow)

Your ROADMAP lists these for Week 2. They're good practice but heavy for Thanksgiving week, so treat them as overflow. Do G1 first (smaller), then G2.

## G1: Assign NIST SP 800-53 Rev. 5 in audit mode

**Goal:** read a regulatory initiative's compliance results as a to-do list, without blocking anything.

**1. Find it**

```powershell
az policy set-definition list --query "[?displayName=='NIST SP 800-53 Rev. 5'].{name:name, display:displayName, type:policyType}" -o table
```

**You should see:** one `BuiltIn` row. If it's empty, search with `contains(displayName,'800-53')` and use the exact text you find.

**2. Add it** (new branch `policy/nist`). Append to `policy-definitions.tf`:

```hcl
data "azurerm_policy_set_definition" "nist_800_53_r5" {
  display_name = "NIST SP 800-53 Rev. 5"
}
```

Append to `policy-assignments.tf`:

```hcl
resource "azurerm_subscription_policy_assignment" "nist_800_53_r5" {
  name                 = "lab-nist-800-53-r5"
  display_name         = "lab: NIST SP 800-53 Rev. 5 (audit only)"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = data.azurerm_policy_set_definition.nist_800_53_r5.id
  enforce              = false # deliberately not var.policy_enforce: this one never blocks
  location             = var.allowed_locations[0]

  # The initiative contains DeployIfNotExists/Modify members, so Azure expects an identity.
  # With enforce = false and no roles granted, it can't change anything.
  identity {
    type = "SystemAssigned"
  }
}
```

PR, merge, and let it settle. If the apply complains about a missing parameter, the error names it: add it to a `parameters = jsonencode({...})` block.

**3. Read the results** (the first scan of a large initiative can take a while; check back later):

```powershell
az policy state trigger-scan --no-wait
az policy state summarize --policy-assignment lab-nist-800-53-r5 --query "results.{nonCompliantResources:nonCompliantResources, nonCompliantPolicies:nonCompliantPolicies}"
az policy state list --policy-assignment lab-nist-800-53-r5 --filter "complianceState eq 'NonCompliant'" --query "[].policyDefinitionReferenceId" -o tsv | Group-Object | Sort-Object Count -Descending | Select-Object -First 10 Count, Name
```

**You should see:** counts of non-compliant policies and resources, then a top-10 list of the rules failing most often.

**Why:** a lab with few resources will be mostly noise, but the habit is the point: assign in audit mode, group the failures, decide what is real. Write two sentences in your notes on one failure you'd fix and one you'd accept.

## G2: DeployIfNotExists, a managed identity, and a remediation task

**Goal:** a policy that *creates* something (a diagnostic setting), run against an existing resource.

**Cost note:** a Log Analytics workspace at low volume costs pennies. Destroy it when you're done.

**1. Find a built-in that fits**

```powershell
az policy definition list --query "[?policyType=='BuiltIn' && contains(displayName,'Log Analytics')].displayName" -o tsv | Select-String -Pattern "network security group"
```

**You should see:** one or more display names for network security groups going to Log Analytics. Pick one. Names change, so use the exact text you see. If nothing matches, replace `network security group` with `storage` or `key vault` and test with that resource type instead.

**2. Read the definition before assigning it** (this is the DeployIfNotExists lesson):

```powershell
$id = az policy definition list --query "[?displayName=='<exact text from step 1>'].name | [0]" -o tsv
az policy definition show --name $id --query "{params:parameters, roles:policyRule.then.details.roleDefinitionIds, type:policyRule.then.details.type}" -o json
```

Find three things: the parameter that takes the workspace ID, the **roles** the policy needs (usually Monitoring Contributor and Log Analytics Contributor), and the **related resource type** it checks for. DeployIfNotExists = "if the resource exists but the related thing doesn't, deploy it using this identity".

**3. Create a throwaway resource that will be non-compliant**

```powershell
az group create --name rg-dine-test --location eastus --tags project=policy-test
az network nsg create --resource-group rg-dine-test --name nsg-dine-test --location eastus
```

**4. Terraform: workspace + assignment with identity** (branch `policy/dine`). In `policy-definitions.tf`:

```hcl
data "azurerm_policy_definition_built_in" "nsg_diag" {
  display_name = "<exact text from step 1>"
}
```

In `policy-assignments.tf`:

```hcl
resource "azurerm_resource_group" "ops" {
  name     = "rg-lab-ops"
  location = var.allowed_locations[0]
  tags     = { (var.required_tag_name) = "azure-lab" }
}

resource "azurerm_log_analytics_workspace" "lab" {
  name                = "log-lab-ops"
  location            = azurerm_resource_group.ops.location
  resource_group_name = azurerm_resource_group.ops.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = azurerm_resource_group.ops.tags
}

resource "azurerm_subscription_policy_assignment" "nsg_diag" {
  name                 = "lab-nsg-diag"
  display_name         = "lab: NSG diagnostics to Log Analytics"
  subscription_id      = data.azurerm_subscription.current.id
  policy_definition_id = data.azurerm_policy_definition_built_in.nsg_diag.id
  location             = var.allowed_locations[0]

  identity {
    type = "SystemAssigned"
  }

  # The parameter name below is a guess: use the name you found in step 2.
  parameters = jsonencode({
    logAnalytics = { value = azurerm_log_analytics_workspace.lab.id }
  })
}
```

Apply through the normal PR loop. The `tags` line uses your `required_tag_name` as the key, so `rg-lab-ops` satisfies the tag rule.

**5. Give the assignment's identity its roles (as you, not CI)**

```powershell
$sub = az account show --query id -o tsv
$principalId = az policy assignment show --name lab-nsg-diag --query identity.principalId -o tsv
az role assignment create --assignee-object-id $principalId --assignee-principal-type ServicePrincipal --role "Monitoring Contributor" --scope "/subscriptions/$sub"
az role assignment create --assignee-object-id $principalId --assignee-principal-type ServicePrincipal --role "Log Analytics Contributor" --scope "/subscriptions/$sub"
```

Use the roles you found in step 2 if they differ.

**Why you, not CI:** the CI identity can create the *assignment* (Resource Policy Contributor). Letting it also grant roles means giving it User Access Administrator or similar, and a pipeline that can grant itself access is a risk you take on deliberately, not by accident.

**6. Remediate the existing NSG**

```powershell
az policy state trigger-scan --no-wait
```

Wait 10 to 15 minutes, confirm the NSG is non-compliant, then:

```powershell
az policy remediation create --name rem-nsg-diag --policy-assignment lab-nsg-diag
az policy remediation show --name rem-nsg-diag --query "{state:provisioningState, deployments:deploymentStatus}" -o json
$nsg = az network nsg show -g rg-dine-test -n nsg-dine-test --query id -o tsv
az monitor diagnostic-settings list --resource $nsg --query "value[].name" -o tsv
```

**You should see:** the remediation `Succeeded` with 1 successful deployment, and a diagnostic setting listed on the NSG.

**New resources:** create a second NSG (`nsg-dine-test2`). Within a scan cycle, the policy deploys the diagnostic setting by itself. That's the difference between an assignment (new resources, automatic) and a remediation task (existing resources, you press the button).

**7. Clean up**

```powershell
az group delete --name rg-dine-test --yes --no-wait
```

Then remove the assignment and workspace in a PR if you don't want them running.

---

# Part G: Wrap-up

## Done when

- [X ] Kubernetes session (Part K) done once guided; you redo it from memory next Monday.
- [ ] Merging to `main` applies guardrails only; lab is dispatch-only (proved with a real merge).
- [ ] `ADMIN_SSH_PUBLIC_KEY` repo variable exists and the lab plan works in CI.
- [ ] `lab-allowed-locations` and `lab-baseline` assignments exist and are enforcing.
- [ ] You ran all four deny tests (three denied, one allowed).
- [ ] The state storage account shows **Exempt**, and the expiry date is in your calendar.
- [ ] No leftover test resources: `az group list -o table`.
- [ ] Overflow, if you got there: `policy-compliance` ran once; `lab/hub-spoke` merged and the lab **destroyed**; Part F done.

## Notes template (add to `LEARNING.md`, same format as Week 1)

```markdown
## Week 2 (date): Azure Policy as Code
- **Shipped:**
- **Broke:**
- **Learned:**
- **Commands I looked up twice:**
- **Next week:** Private Link and private DNS (Week 3)
```

Prompts to jog your memory:

- Which `az policy` query did you have to look up?
- What did the audit find in your own resources?
- Which workflow key still confuses you?
- Did the deny message actually tell you what to fix?
- Which of the three namespace commands did you reach for first, and was it the right one?

## If you finish early (stretch goals)

1. **`Modify` effect.** Assign the built-in "Inherit a tag from the resource group if missing". Same identity-and-roles pattern as G2, with `Tag Contributor`.
2. **Refactor into a module.** You said you want to try modules in later labs. Move the policy files into `terraform/modules/policy-baseline` with inputs `allowed_locations`, `required_tag_name`, `enforce`, and call it from `envs/guardrails`.
3. **Try `Audit` via parameter.** Override the custom initiative member's `effect` to `Audit` through `parameter_values`, apply, and watch a storage creation succeed but show as non-compliant.

---

# Appendix A: Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `AuthorizationFailed ... Microsoft.Authorization/policyDefinitions/write` in CI | CI identity lacks the policy role | Step A.3 |
| No **Run workflow** button | The workflow file isn't on `main` yet, or `workflow_dispatch` is missing from `on:` | Merge to `main`; check the `on:` block |
| `AADSTS700213` on a dispatch run | Dispatched from a branch, so the OIDC subject doesn't match | Use `--ref main`; don't add `environment:` |
| Lab applied on merge anyway | The apply condition in `terraform.yml` wasn't narrowed | Re-check Step A.7 against your file's shape |
| `Invalid workflow file` on GitHub | YAML indentation or a bad key | Run `actionlint`; fix the line it names |
| Terraform: `no policy definition found` for a display name | Built-in renamed or the text differs | Run the `az policy definition list` check (Step C4.1) |
| `InvalidPolicyRule` / alias not found | Wrong alias spelling | Alias discovery command (Step C3.2) |
| `InvalidPolicyParameters` | Parameter name or JSON shape mismatch | Compare names in the definition's `parameters` file vs the assignment `jsonencode` |
| Duplicate `data "azurerm_subscription" "current"` | Already declared by the budget code | Delete the duplicate (Step C1.2) |
| Deny test succeeds | Assignment hasn't propagated (up to ~30 min), or `enforce` is still off | Wait; run `az policy assignment list` and check `enforcementMode` |
| Compliance queries return nothing | No scan yet, or `Microsoft.PolicyInsights` isn't registered | `az policy state trigger-scan --no-wait`; Step 1.2 |
| Variable set to `AAAA...` only | Copied part of the key | Re-run Step A.5 and confirm the value starts with `ssh-ed25519 AAAA` |
| `--query` returns nothing | JMESPath is case-sensitive | `appId`, not `appID`; `id`, not `Id` |
| Updating the state storage account (even a tag) is denied | The custom rule is enforced and the account has public network access on | Exemption (Part D.3), or don't touch the account |
| Guardrails plan: `No value for required variable tfstate_storage_account` | The `TF_VAR_` lines or your `terraform.tfvars` entries are missing | Step D.3.1 |
| `terraform init` fails in the dispatch workflow | `-backend-config` flags differ from `terraform.yml` | Copy the `init` block from `terraform.yml`, changing only `key=lab/terraform.tfstate` |
| `gh` or `az` argument loses its quotes | PowerShell 5.1 native-arg quoting | Pipe JSON via stdin; put quotes around `"-backend-config=backend.hcl"` |

### Emergency brake: policy is blocking something it shouldn't

1. **Preferred (keeps Terraform honest):** PR that sets `policy_enforce` back to `false`, then merge. Back to audit mode within a minute or two of apply.
2. **Fast path:** use `az policy assignment update -h` to confirm the `--enforcement-mode` flag, then set `DoNotEnforce` on the named assignment. Do the PR afterwards, or Terraform will drift and flip it back on the next apply.

# Appendix B: Where to look things up

This is the "reference of where to pull from" you asked for in Week 1.

| I need... | Go to |
|---|---|
| The Terraform resource arguments and an example | `registry.terraform.io/providers/hashicorp/azurerm/latest/docs`, search the resource name (`azurerm_subscription_policy_assignment`). Copy "Example Usage", then read "Argument Reference" |
| A built-in policy's exact JSON | The `Azure/azure-policy` GitHub repo, `built-in-policies/policyDefinitions`; or `az policy definition show` |
| What `if`/`then`, fields, aliases and effects mean | Microsoft Learn → Azure Policy → Concepts: "Definition structure", "Effects", "Assignment structure" |
| A working Terraform + Policy example | Microsoft Learn: "Quickstart: Create a policy assignment ... using Terraform" |
| A resource property's alias | `az provider show ... --expand "resourceTypes/aliases"` (Step C3.2) |
| Workflow syntax and trigger rules | `docs.github.com` → Actions → Reference → Workflow syntax; run `actionlint` to check |
| OIDC subject error details | The `AADSTS700213` message itself prints the real subject GitHub sent |
| A `gh` subcommand's flags | `gh <command> --help`, for example `gh workflow run --help` |

# Appendix C: Command cheat card

```powershell
# The PR loop (after editing on a branch)
git switch -c <branch>        # new branch
git add <paths>               # stage
git commit -m "<message>"     # save
git push -u origin <branch>   # first push of this branch
gh pr create --fill           # PR from the commit message
gh pr checks --watch          # wait for CI
gh pr merge --squash --delete-branch
git switch main; git pull

# Workflows
gh workflow list
gh workflow run <file.yml> --ref main -f <input>=<value>
gh run list --limit 3
gh run watch
gh run view --log

# Policy
az policy definition list --query "[?displayName=='<name>'].name | [0]" -o tsv
az policy assignment list --query "[].{name:name, enforce:enforcementMode}" -o table
az policy state trigger-scan --no-wait
az policy state summarize
az policy state list --filter "complianceState eq 'NonCompliant'" -o table
```
