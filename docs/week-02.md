# Week 2: Azure Policy as Code (and making the lab manual-only)

**Plan slot:** Week 2 of 14 (Nov 2026 to Feb 2027)
**Budget:** about 6 sessions of roughly 1 hour. Day 1 is the longest.
**Shells:** Windows PowerShell 5.1 for almost everything. The Pis only appear in an optional health check.
**Repo:** `Wakethelight/homelab-wake1` (private)

---

## 0. What we're building

By the end of this week you will have:

- **CI fixed.** Merging to `main` applies **guardrails only**. The `lab` env (hub-spoke + test VM) only applies or destroys when you press a **Run workflow** button (`workflow_dispatch`). The VM can no longer bill you by accident.
- **The VM SSH key wired into CI** as a repo variable, so the lab plan stops failing on `admin_ssh_public_key`.
- **Azure Policy managed in Terraform** in `terraform/envs/guardrails`:
  - a built-in policy assigned (Allowed locations)
  - one **custom** policy definition written as JSON (storage accounts must not allow public blob access)
  - an **initiative** (policy set) bundling three policies, assigned once
  - a staged rollout: **audit first, then enforce**
  - deny tests that prove it works
  - an **exemption** with an expiry date
- **A weekly compliance report** workflow you write yourself.
- **`lab/hub-spoke` finally merged**, safely, and tested against your own policies.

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
  terraform.yml                  # edited: lab no longer applied on merge
  terraform-lab-dispatch.yml     # NEW: manual plan/apply/destroy for lab
  policy-compliance.yml          # NEW: weekly compliance report
terraform/
  policies/definitions/
    storage-no-public-blob.rules.json        # NEW
    storage-no-public-blob.parameters.json   # NEW
  envs/guardrails/
    policy-variables.tf          # NEW
    policy-definitions.tf        # NEW
    policy-assignments.tf        # NEW
docs/week-02.md                  # this file
```

### Day plan

| Day | Focus | Parts |
|---|---|---|
| 1 | CI split, RBAC for policy, SSH key variable | A |
| 2 | Policy concepts, CLI exploration, first assignment (audit mode) | B, C1 |
| 3 | Read compliance results, write the custom definition | C2, C3 |
| 4 | Initiative + baseline assignment (still audit mode) | C4 |
| 5 | Flip to enforce, deny tests, exemption | D |
| 6 | Compliance workflow, land `lab/hub-spoke`, test, destroy | E |
| 7 | Notes and catch-up | F |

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

### Step 1.4 (optional, 2 min): Pi health check

You're still watching pi-node2. Use whatever host names are in your `~/.ssh/config`:

```powershell
foreach ($n in "pi-node1","pi-node2","pi-node3") { $n; ssh $n "vcgencmd get_throttled" }
```

Then on pi-node1:

```bash
k get nodes
```

**You should see:** `throttled=0x0` for each node, and 3 nodes `Ready`.

**If not:** `0x50005` (or anything non-zero) means under-voltage or throttling. Per your Week 1 notes, photograph the HDMI console before rebooting and swap the cable or port.

---

# Part A: Make the lab manual-only (Day 1)

**Goal:** `lab` never applies on merge, and the CI identity is allowed to manage policy.

## Step A.1: Create a branch

```powershell
git switch -c ci/lab-dispatch-only
```

**Why:** `-c` creates the branch and switches to it in one command. All work happens on a branch; `main` only changes through a PR.

## Step A.2: Read your current workflow (don't skip this)

I haven't seen your `terraform.yml`, so look at what's actually there before changing it. Find the five things you need:

```powershell
Select-String -Path .github\workflows\terraform.yml -Pattern 'lab|guardrails|ARM_|vars\.|init|apply|working-directory|setup-terraform'
```

**You should see:** a list of matching lines with line numbers. Write down these five answers:

| Question | Where to look in the output |
|---|---|
| Are `lab` and `guardrails` in a **matrix** or in **separate jobs**? | lines with `matrix` or `env:` lists, or two job names |
| What are your Azure variable names? | `vars.AZURE_CLIENT_ID`-style lines (yours may differ) |
| What does `terraform init` look like? | the `init` line (does it have `-backend-config=backend.hcl`?) |
| Which Terraform version is pinned? | `setup-terraform` and `terraform_version` |
| Which condition gates the apply? | an `if:` near `apply`, probably `github.ref == 'refs/heads/main'` |

Also check whether `backend.hcl` is committed or generated in CI:

```powershell
git ls-files terraform/envs/lab terraform/envs/guardrails
```

**You should see:** `backend.hcl` listed if it's committed. If it isn't listed, your workflow must create it, so copy that approach into the new workflow in Step A.5.

### Workflow anatomy (the part you said you want to get better at)

A workflow file is a tree. Every file you write this week uses the same few keys:

| Key | What it does | Example |
|---|---|---|
| `on:` | **When** it runs | `pull_request`, `push`, `workflow_dispatch`, `schedule` |
| `permissions:` | What the job's GitHub token may do | `id-token: write` is required for Azure OIDC |
| `env:` | Environment variables for every step below it | `ARM_USE_OIDC: "true"` |
| `jobs:` | A map of jobs, each on its own fresh runner (`runs-on:`) | `lab:` |
| `steps:` | The list of things a job does, in order | each item starts with `- ` |
| `uses:` | Run a packaged action | `actions/checkout@v4` |
| `run:` | Run shell commands | `terraform plan` |
| `if:` | Skip this step unless true | `github.ref == 'refs/heads/main'` |
| `with:` | Inputs to a `uses:` action | `terraform_version: "~> 1.9"` |

Syntax rules that bite:

- **Indentation is the structure.** Use 2 spaces, never tabs.
- `- name:` starts a new list item. Keys inside the item line up under `name`, not under the dash.
- A value starting with `${{` or containing `: ` should be quoted.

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

Create `.github/workflows/terraform-lab-dispatch.yml`:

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
  ARM_CLIENT_ID: ${{ vars.AZURE_CLIENT_ID }}            # <- match your variable names (Step A.2)
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}
  ARM_SUBSCRIPTION_ID: ${{ vars.AZURE_SUBSCRIPTION_ID }}
  TF_VAR_admin_ssh_public_key: ${{ vars.ADMIN_SSH_PUBLIC_KEY }}
  TF_IN_AUTOMATION: "true"

jobs:
  lab:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: terraform/envs/lab
    steps:
      - uses: actions/checkout@v4

      - uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: "~> 1.9"                   # <- use the same pin as terraform.yml

      - name: Init
        run: terraform init -input=false -backend-config=backend.hcl   # <- copy your terraform.yml init line

      - name: Validate
        run: terraform validate

      - name: Plan
        if: inputs.action != 'destroy'
        run: terraform plan -input=false -out=tfplan

      - name: Plan (destroy)
        if: inputs.action == 'destroy'
        run: terraform plan -destroy -input=false -out=tfplan

      - name: Apply the saved plan
        if: inputs.action != 'plan' && github.ref == 'refs/heads/main'
        run: terraform apply -input=false tfplan
```

**Why each design choice:**

- `workflow_dispatch` with a `choice` input gives a dropdown on the **Run workflow** button. Nothing runs on push or PR, so merging can't touch the lab.
- Apply and destroy are the same step. The only difference is whether the saved plan was made with `-destroy`. Applying a **saved plan** means you apply exactly what was planned.
- `github.ref == 'refs/heads/main'` is a belt-and-braces guard. Your federated credentials only trust `main` and `pull_request`, so a run from another branch would fail at login anyway; this makes the intent explicit.
- Do **not** add an `environment:` key to this job. It changes the OIDC subject to `...:environment:<name>`, which has no federated credential, and you'd get `AADSTS700213` again.
- `TF_VAR_admin_ssh_public_key` is how Terraform reads variables from the environment: `TF_VAR_` plus the variable name.

## Step A.7: Stop `terraform.yml` from applying `lab`

Open `.github\workflows\terraform.yml` and find the apply step or job (from Step A.2). The PR checks stay exactly as they are (fmt, validate, tflint, checkov, plan for both envs). Only the **apply on push to main** changes. Pick the shape that matches your file.

**Shape 1: one job with a matrix (`env: [guardrails, lab]`).** Add one condition to the apply step:

```yaml
      - name: Terraform apply
        if: github.event_name == 'push' && github.ref == 'refs/heads/main' && matrix.env == 'guardrails'
        run: terraform apply -auto-approve -input=false
```

Use whatever your matrix key is called. If it isn't `env`, change `matrix.env`.

**Shape 2: separate jobs.** Delete the lab apply job, or add `if: false` to it while you finish this PR.

Also give the plan step the SSH key, so PR plans for the lab env stop failing. In the job-level `env:` block, add:

```yaml
      TF_VAR_admin_ssh_public_key: ${{ vars.ADMIN_SSH_PUBLIC_KEY }}
```

It is harmless for `guardrails`: Terraform ignores `TF_VAR_` values for variables a config doesn't declare.

Then, in this PR only, add `.github/workflows/**` to any `paths:` filter your `on:` block has, so changes to workflow files get checked.

**Why:** the old design was "merge to main = apply everything". The new rule is "merge to main = apply guardrails; lab changes only when a human presses the button".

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

**You should see:** Init, Validate and Plan succeed, and **"Apply the saved plan" shows as skipped** (grey). The lab env on `main` may plan "No changes", or show whatever it currently holds.

**Day 1 done when:** the dispatch plan run is green and `terraform.yml`'s lab apply is gone.

---

# Part B: Azure Policy, the parts (Day 2, 20 min of reading + exploring)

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

**Why:** you will write your own definition on Day 3. Reading three or four built-ins first shows you the shape: `if` → `field` + operator (`equals`, `notIn`, `exists`...) → `then.effect`. `field` names are either basics (`type`, `location`, `tags['x']`) or **aliases** (like `Microsoft.Storage/storageAccounts/allowBlobPublicAccess`).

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

# Part C: Build it in Terraform (Days 2 to 4)

Pattern for every PR this week: **branch → edit → push → PR → read the plan → merge → watch apply → verify with `az`.** The guardrails apply is automatic on merge, so read the PR plan carefully.

## C1: First assignment, audit mode (Day 2, about 40 min)

### Step C1.1: Branch

```powershell
git switch -c policy/allowed-locations
```

### Step C1.2: Check for an existing subscription data source

My code uses `data "azurerm_subscription" "current" {}`. Your budget code probably already declares it, and a duplicate breaks `terraform validate`.

```powershell
Select-String -Path terraform\envs\guardrails\*.tf -Pattern 'azurerm_subscription" "current"'
```

If it prints a match, **don't** add the data source again; the rest of my code reuses the existing one. If it prints nothing, add it (shown below).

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
# Only add this if Step C1.2 found NO existing data source:
# data "azurerm_subscription" "current" {}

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

## C2: Read the compliance results (Day 3, first 20 min)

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

## C3: A custom definition written as JSON (Day 3)

### Step C3.1: Branch

```powershell
git switch -c policy/custom-storage
```

### Step C3.2: Discover the alias you need

Custom rules reference **aliases**. Here is how to find one instead of guessing:

```powershell
az provider show --namespace Microsoft.Storage --expand "resourceTypes/aliases" --query "resourceTypes[?resourceType=='storageAccounts'].aliases[].name" -o tsv | Select-String "allowBlobPublicAccess"
```

**You should see:** `Microsoft.Storage/storageAccounts/allowBlobPublicAccess`.

**Why:** the alias is the policy-world name for a resource property. This command is how you find the right one for any property.

### Step C3.3: Create the rule file

Create `terraform/policies/definitions/storage-no-public-blob.rules.json`:

```json
{
  "if": {
    "allOf": [
      {
        "field": "type",
        "equals": "Microsoft.Storage/storageAccounts"
      },
      {
        "anyOf": [
          {
            "field": "Microsoft.Storage/storageAccounts/allowBlobPublicAccess",
            "exists": "false"
          },
          {
            "field": "Microsoft.Storage/storageAccounts/allowBlobPublicAccess",
            "equals": "true"
          }
        ]
      }
    ]
  },
  "then": {
    "effect": "[parameters('effect')]"
  }
}
```

**Reading it aloud:** *if* the resource is a storage account *and* (the public-access property is missing *or* is `true`), *then* apply whatever effect the parameter says.

### Step C3.4: Create the parameters file

Create `terraform/policies/definitions/storage-no-public-blob.parameters.json`:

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
Get-Content terraform\policies\definitions\storage-no-public-blob.rules.json -Raw | ConvertFrom-Json | Out-Null
Get-Content terraform\policies\definitions\storage-no-public-blob.parameters.json -Raw | ConvertFrom-Json | Out-Null
```

**You should see:** no output. A parse error prints a message with a position.

### Step C3.5: Add the definition to `policy-definitions.tf`

Append:

```hcl
resource "azurerm_policy_definition" "storage_no_public_blob" {
  name         = "lab-storage-no-public-blob"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "lab: Storage accounts must not allow public blob access"
  description  = "Denies (or audits) storage accounts that allow anonymous blob access."
  metadata     = jsonencode({ category = "Storage", version = "1.0.0" })

  policy_rule = file("${path.module}/../../policies/definitions/storage-no-public-blob.rules.json")
  parameters  = file("${path.module}/../../policies/definitions/storage-no-public-blob.parameters.json")
}
```

**Argument notes:**

- `mode = "Indexed"`: the rule only evaluates resource types that support tags and location. Use `"All"` for resource groups and subscriptions. Storage accounts are fine with `Indexed`.
- `file(...)` reads the JSON from disk. This is the "policy as code" part: rules are reviewable files in git, not blobs inside HCL.
- `${path.module}/../../policies/...` walks from `terraform/envs/guardrails` up to `terraform/policies`.

Format, commit, and hold the PR until you have also done C4 (it's all one logical change), or open it now and add C4 later. Your choice; the plan should show `1 to add` for this step alone.

---

## C4: An initiative and the baseline assignment (Day 4)

An **initiative** bundles definitions so you assign, parameterise and report on them as one unit. We bundle three:

| Reference ID | Definition | Source |
|---|---|---|
| `requireTagOnRg` | Require a tag on resource groups | built-in |
| `storageNoPublicBlob` | lab: Storage accounts must not allow public blob access | your custom one |
| `storageSecureTransfer` | Secure transfer to storage accounts should be enabled | built-in |

### Step C4.1: Check the built-in display names exist

```powershell
az policy definition list --query "[?displayName=='Require a tag on resource groups' || displayName=='Secure transfer to storage accounts should be enabled'].{name:name, display:displayName}" -o table
```

**You should see:** both display names, one row each. If a name is missing or duplicated, search by a fragment (`--query "[?contains(displayName,'Require a tag')].displayName"`) and fix the exact text in the Terraform below. Microsoft occasionally renames built-ins.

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
    reference_id         = "storageNoPublicBlob"
    policy_definition_id = azurerm_policy_definition.storage_no_public_blob.id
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
    content = "Lab baseline: resource groups need a '${var.required_tag_name}' tag; storage accounts must block public blobs and require HTTPS."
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

**You should see in the plan:** `Plan: 3 to add` (custom definition, initiative, assignment) if you do C3 and C4 in one PR.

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

**What you'll probably see:** `rg-lab-tfstate` non-compliant on `requireTagOnRg` if it has no tag. Possibly `stlabtfstate19140` non-compliant on `storageNoPublicBlob`. That second one is a real finding, not a bug: Terraform's `azurerm_storage_account` historically defaults `allow_nested_items_to_be_public` to `true`, and anything created with the CLI defaults may also be flagged.

### Step C4.6: Fix what the audit found

Tag the state resource group. This does not touch Terraform state or the backend.

```powershell
az group update --name rg-lab-tfstate --set tags.project=lab
```

Look at the state storage account's current setting, and turn public blob access off:

```powershell
az storage account show --name stlabtfstate19140 --resource-group rg-lab-tfstate --query allowBlobPublicAccess
az storage account update --name stlabtfstate19140 --resource-group rg-lab-tfstate --allow-blob-public-access false
```

**Why this is safe:** your backend authenticates with Entra, not anonymous blob access, so nothing in the Terraform flow depends on public access.

Use your own tag name if `required_tag_name` isn't `project`.

Next, find tagging gaps in **your Terraform code**. These will be denied on enforce day:

```powershell
az group list --query "[?tags==null].name" -o tsv
```

For every resource group that Terraform creates (look in `envs/lab` and on the `lab/hub-spoke` branch), add:

```hcl
  tags = {
    project = "lab"
  }
```

Do that for any `azurerm_storage_account` too: set `allow_nested_items_to_be_public = false`.

---

# Part D: Enforce, prove it, exempt (Day 5)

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

**You should see:** the group created. It has a tag and is in an allowed region.

**Test 1: untagged resource group is denied**

```powershell
az group create --name rg-policy-untagged --location eastus
```

**You should see:** an error containing `RequestDisallowedByPolicy` and your non-compliance message ("Lab baseline: resource groups need a 'project' tag..."). Its exact shape varies a little by CLI version.

**Test 2: wrong region is denied**

```powershell
$name = "stpolicytest" + (Get-Random -Maximum 99999)
az storage account create --name $name --resource-group rg-policy-test --location westeurope --sku Standard_LRS
```

**You should see:** `RequestDisallowedByPolicy` naming `lab-allowed-locations` and the message "Lab policy: create resources only in eastus, eastus2."

**Test 3: public blob access is denied**

```powershell
az storage account create --name $name --resource-group rg-policy-test --location eastus --sku Standard_LRS --allow-blob-public-access true
```

**You should see:** `RequestDisallowedByPolicy` naming your custom `lab-storage-no-public-blob`.

**Test 4: the compliant version succeeds (never skip the positive test)**

```powershell
az storage account create --name $name --resource-group rg-policy-test --location eastus --sku Standard_LRS --allow-blob-public-access false
```

**You should see:** the account created.

Clean up:

```powershell
az group delete --name rg-policy-test --yes --no-wait
```

**If a deny test succeeds when it shouldn't:** the assignment hasn't propagated yet. Wait 10 minutes and retry. If it still succeeds, check `enforcementMode`, then your region list, then see Troubleshooting.

**Why the positive test matters:** a policy that blocks everything also "passes" every deny test. Always prove the allowed path still works.

## Step D.3: Make an exemption (and understand why they're debt)

Pretend you can't tag `rg-lab-tfstate` right now. First remove the tag so the exemption has something to do:

```powershell
az group update --name rg-lab-tfstate --remove tags.project
```

Create `policy-exemptions.tf` in `terraform/envs/guardrails`:

```hcl
data "azurerm_resource_group" "tfstate" {
  name = "rg-lab-tfstate"
}

resource "azurerm_resource_group_policy_exemption" "tfstate_tag" {
  name                            = "tfstate-rg-tag-waiver"
  resource_group_id               = data.azurerm_resource_group.tfstate.id
  policy_assignment_id            = azurerm_subscription_policy_assignment.lab_baseline.id
  policy_definition_reference_ids = ["requireTagOnRg"]
  exemption_category              = "Waiver"
  display_name                    = "State RG is bootstrapped by hand, not Terraform"
  expires_on                      = "2027-03-01T00:00:00Z"
}
```

Branch, PR, merge as before (`policy/exemption`). Then scan and look:

```powershell
az policy state trigger-scan --no-wait
```

Wait 10 to 15 minutes:

```powershell
az policy state list --filter "complianceState eq 'Exempt'" --query "[].{resource:resourceId, assignment:policyAssignmentName}" -o table
```

**You should see:** `rg-lab-tfstate` listed as **Exempt** for the baseline assignment, not NonCompliant.

**Argument notes:**

- `policy_definition_reference_ids` narrows the waiver to **one member** of the initiative (`requireTagOnRg`). The storage rules still apply to that group. Leave it out and the whole initiative is waived, which is almost never what you want.
- `exemption_category`: `Waiver` = "we accept this risk". `Mitigated` = "the intent is met another way".
- `expires_on`: when the exemption lapses. After that date the resource becomes non-compliant again. **An exemption without an expiry is a permanent hole nobody remembers.**

**Now do the right thing and remove the debt.** Re-tag the group, then delete the exemption in a follow-up PR (`policy/remove-exemption`):

```powershell
az group update --name rg-lab-tfstate --set tags.project=lab
```

Delete `policy-exemptions.tf`, commit, push, PR, merge. The plan should say `1 to destroy`.

**Compare the two tools:**

| Tool | Use when |
|---|---|
| `not_scopes` on the assignment | a whole scope should never be judged by this assignment |
| exemption (`Waiver` / `Mitigated`) | a specific exception that should be recorded, justified and ideally expire |

---

# Part E: Reporting and landing the hub-spoke lab (Day 6)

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

In `terraform/envs/lab/variables.tf`, find `admin_ssh_public_key` and replace it with:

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

And wherever the VM uses the key, wrap it with `trimspace()`:

```hcl
public_key = trimspace(var.admin_ssh_public_key)
```

**Why:** this turns last week's cryptic "placeholder fails to decode" error into a plain-English message at plan time, and `trimspace` removes the stray newline that piping can add.

### Step E2.3: Add tags and secure storage if the lab creates them

Make sure every resource group in `envs/lab` has `tags = { project = "lab" }` (see Step C4.6). This is the thing your policy will check at apply time.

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

# Part F: Wrap-up (Day 7)

## Done when

- [ ] Merging to `main` applies guardrails only; lab is dispatch-only (proved with a real merge).
- [ ] `ADMIN_SSH_PUBLIC_KEY` repo variable exists and the lab plan works in CI.
- [ ] `lab-allowed-locations` and `lab-baseline` assignments exist and are enforcing.
- [ ] You triggered all four deny tests (three denied, one allowed).
- [ ] You made an exemption, saw `Exempt`, then removed it.
- [ ] `policy-compliance` ran once successfully.
- [ ] `lab/hub-spoke` is merged and the lab is **destroyed**.
- [ ] No leftover test resources: `az group list -o table`.

## Notes template (copy into `docs/week-02-notes.md`, same format as Week 1)

```markdown
## Week 2 (date): Azure Policy as Code
- **Shipped:**
- **Broke:**
- **Learned:**
- **Commands I looked up twice:**
- **Overall notes**
```

Prompts to jog your memory:

- Which `az policy` query did you have to look up?
- What did the audit find in your own resources?
- Which workflow key still confuses you?
- Did the deny message actually tell you what to fix?

## If you finish early (stretch goals)

1. **`Modify` effect.** Assign the built-in "Inherit a tag from the resource group if missing". It needs a managed identity on the assignment (`identity { type = "SystemAssigned" }` plus a `location`) and a role assignment for that identity (`Tag Contributor`). That is where Policy meets RBAC; your CI principal will need role-assignment rights for it, so plan that deliberately.
2. **Refactor into a module.** You said you want to try modules in later labs. Move the three policy files into `terraform/modules/policy-baseline` with inputs `allowed_locations`, `required_tag_name`, `enforce`, and call it from `envs/guardrails`.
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
