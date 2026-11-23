# Week 2 add-on: lifecycle tags, first modules, and splitting the lab

**Where you are:** Part A of `week-02.md` is done (manual lab workflow) and C1 is done (Allowed locations assigned, now enforcing). C3 and C4 (custom definition and initiative) are **not** built yet, so this add-on slots into them.

**What we're building**

- A **`lifecycle` tag** (`ephemeral` or `permanent`) on every resource group, required by policy.
- **Three small modules** (`tags`, `resource-group`, `linux-vm`) that `envs` call instead of repeating resource blocks.
- The lab **split in two**: `lab-core` (permanent, applies on merge) and `lab-ephemeral` (manual, destroyed on a schedule).
- Decision record: `docs/adr/0002-resource-lifecycle.md`.

**Not in this add-on:** the scheduled auto-destroy workflow and the tag-based sweeper. They need two answers from you first (see the end).

**Time:** about 3 sessions. Do the steps in order; each ends with something you can check.

---

## 0. Unpack and look

Unzip the pack at the **repo root** (the folder containing `terraform/` and `docs/`), then unblock the files, as with other downloads:

```powershell
Get-ChildItem -Recurse -File | Unblock-File
git status
```

**You should see:** new files under `terraform/modules/`, `terraform/envs/lab-core/`, `terraform/envs/lab-ephemeral/`, `terraform/policies/definitions/` (two `rg-lifecycle-tag` files), `docs/adr/` and `docs/`. Nothing existing should show as modified.

**Why first:** you want the files visible before changing any code. Nothing runs until Step 4.

Make the line endings right before any `git add` (this pack's files use LF; if you set up `.vscode/settings.json` earlier, new files from your editor already will):

```powershell
git add -N .
```

If Git prints CRLF warnings for any of them, rerun the conversion loop from the earlier line-endings fix.

---

## 1. Decide the threshold and commit the ADR (15 min)

Open `docs/adr/0002-resource-lifecycle.md`. It proposes: everything with no idle cost is **permanent**; something with an idle cost is permanent only when it is **about $5 a month or less**, and **all permanent idle costs together stay at about $10 a month or less** (20% of your $50 budget).

**Do:**

1. Open the Azure pricing calculator for your region and fill the last column of the table with your own estimates. Look especially at: a private endpoint, a Log Analytics workspace at your expected volume, a private DNS zone, and a small Linux VM (stopped and running).
2. Change the thresholds in "Decision 4" if the numbers don't fit you.
3. Change `Status: proposed` to `accepted`.

**Why a threshold at all:** "low cost is OK to leave on" is a judgement. Writing the number down means you apply the same test to the next resource, and you can see when the permanent total creeps up.

**About the NVA:** if you use a small Linux VM, its compute and disk (plus any fixed public IP) probably land over $5. That makes it `ephemeral` by default. If a *stopped* VM plus its disk is under the threshold, you could keep it permanent but powered off. That is a decision for the week we build it.

---

## 2. Add the lifecycle policy (Thu, part of C3 and C4)

### Step 2.1: Tag your existing resource groups first

The policy denies resource groups without the tag, so fix the ones you own **before** enforcing:

```powershell
az group list --query "[].{name:name, project:tags.project, lifecycle:tags.lifecycle}" -o table
```

**You should see:** every group in the subscription. Expect `rg-lab-tfstate` with no tags, possibly `NetworkWatcherRG` (created by Azure), and any `DefaultResourceGroup-*` or `cloud-shell-storage-*` groups.

Tag each group you intend to keep:

```powershell
az group update --name rg-lab-tfstate --set tags.project=azure-lab tags.lifecycle=permanent
az group update --name NetworkWatcherRG --set tags.project=azure-lab tags.lifecycle=permanent
az group update --name rg-network-dev --set tags.project=azure-lab tags.lifecycle=permanent
```

Skip any command whose group doesn't exist. Delete groups you don't need, or tag them `permanent` the same way.

**Why not just exempt them:** an exemption is paperwork you carry forever. A tag takes ten seconds.

### Step 2.2: Check the JSON, then add the definition to Terraform

```powershell
Get-Content terraform\policies\definitions\rg-lifecycle-tag.rules.json -Raw | ConvertFrom-Json | Out-Null
Get-Content terraform\policies\definitions\rg-lifecycle-tag.parameters.json -Raw | ConvertFrom-Json | Out-Null
```

**You should see:** no output (both parse).

Read the rule once before you use it:

- It applies to resource groups only (`type` equals `Microsoft.Resources/subscriptions/resourceGroups`).
- `not ... in` means: if the tag's value is **not** one of `allowedValues` (and a missing tag counts as not in the list), the effect fires.
- The tag name and the allowed values are **parameters**, so the same definition can enforce a different tag later.

Append to `terraform/envs/guardrails/policy-definitions.tf`:

```hcl
resource "azurerm_policy_definition" "rg_lifecycle_tag" {
  name         = "lab-rg-lifecycle-tag"
  policy_type  = "Custom"
  mode         = "All"
  display_name = "lab: Resource groups must have a valid lifecycle tag"
  description  = "Resource groups must carry lifecycle = ephemeral or permanent."
  metadata     = jsonencode({ category = "Tags", version = "1.0.0" })

  policy_rule = file("${path.module}/../../policies/definitions/rg-lifecycle-tag.rules.json")
  parameters  = file("${path.module}/../../policies/definitions/rg-lifecycle-tag.parameters.json")
}
```

**Note `mode = "All"`:** `Indexed` only evaluates resource types that support tags and location, and resource groups aren't evaluated in that mode. This is the first definition where the mode matters.

### Step 2.3: Use this initiative instead of the one in C4.3

When you reach C4.3 in `week-02.md`, build the initiative with **four** members instead of three. The new member is `lifecycleTagOnRg`:

```hcl
resource "azurerm_policy_set_definition" "lab_baseline" {
  name         = "lab-baseline"
  policy_type  = "Custom"
  display_name = "lab: baseline guardrails"
  description  = "Tag hygiene and storage hardening for the lab subscription."
  metadata     = jsonencode({ category = "Lab", version = "1.0.0" })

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
    reference_id         = "lifecycleTagOnRg"
    policy_definition_id = azurerm_policy_definition.rg_lifecycle_tag.id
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

Two tag rules, on purpose: the built-in checks that a `project` tag exists (any value), and your custom one checks that `lifecycle` has one of two values.

Also change the assignment's `non_compliance_message` so people know what to do:

```hcl
  non_compliance_message {
    content = "Lab baseline: resource groups need '${var.required_tag_name}' and lifecycle = ephemeral or permanent; storage accounts must disable public network access and require HTTPS."
  }
```

Then continue with C4.5 (PR, merge, audit scan) exactly as written. Keep `policy_enforce = false` until the groups are tagged and the new env is applied (Step 4).

### Step 2.4: Test it when you flip to enforce (Part D)

```powershell
az group create --name rg-policy-badtag --location eastus --tags project=policy-test lifecycle=forever
```

**You should see:** `RequestDisallowedByPolicy`.

```powershell
az group create --name rg-policy-goodtag --location eastus --tags project=policy-test lifecycle=ephemeral
az group delete --name rg-policy-goodtag --yes --no-wait
```

**You should see:** the second group created, then deleted. Always run the allowed case too.

**Watch for these as they appear:** Azure itself creates some groups (`MC_*` for AKS in Week 4, `NetworkWatcherRG`, Cloud Shell storage groups). If one is denied, either tag it or give it a narrow, dated exemption. For AKS, check whether tags on the cluster flow to the node resource group before Week 4.

---

## 3. Modules: read before you use (30 min)

### What a module is

A module is a folder of `.tf` files that you call like a function. Inputs are `variable` blocks, results are `output` blocks, and the caller passes values in `module "name" { source = "..." ... }`.

```text
terraform/modules/
  tags/             builds the standard tag map. Creates no resources.
  resource-group/   a resource group that refuses to exist without a valid lifecycle tag.
  linux-vm/         NIC + VM + optional nightly shutdown. No public IP.
```

### What to notice in each

| Module | Thing to look at |
|---|---|
| `tags` | `variable "lifecycle_class"` is not called `lifecycle`: Terraform reserves that name for module inputs. The tag **key** is still `lifecycle`. The `validation` block rejects any other value at plan time. |
| `resource-group` | The `tags` variable has a `validation` that insists `lifecycle` is present, so you can't forget to use the `tags` module. |
| `linux-vm` | Sensible defaults (`Standard_B1s`, Ubuntu 24.04) and a few optional inputs: `private_ip_address` and `ip_forwarding_enabled` for an NVA, `custom_data` for cloud-init, `auto_shutdown_time` for the nightly shutdown. |

### Rules of thumb for the next module you write

- **Few inputs, each with a good default or a validation.** The caller should type only what differs.
- **No `provider` blocks inside a module.** The caller's provider is used. Modules declare `required_providers` only.
- **Outputs are the contract.** Export what callers need (`id`, `name`, `private_ip_address`) and nothing else.
- **Start with a single caller.** Extract a module when you are about to copy the same block a second time, not before. Three modules is plenty for this week.
- **Local path sources** (`source = "../../modules/tags"`) mean no versioning. Later, tag releases of a modules repo and pin versions like you do at work.

### Step 3.1: Validate everything without touching Azure

```powershell
terraform fmt -recursive terraform
terraform -chdir=terraform/envs/lab-core init -backend=false
terraform -chdir=terraform/envs/lab-core validate
terraform -chdir=terraform/envs/lab-ephemeral init -backend=false
terraform -chdir=terraform/envs/lab-ephemeral validate
```

**You should see:** `fmt` printing the names of any files it reformatted (that's fine; I wrote these without running `fmt`), then `Success! The configuration is valid.` twice.

- `-backend=false` skips the Azure state backend, so this works offline and with no credentials.
- `init` is needed because it also "installs" the local modules.

**If `validate` fails:** it names the file and line. Most likely causes are an argument the provider calls something different in your installed version (compare with the registry page for the resource) or an indent that `fmt` didn't catch. Tell me the exact error and I'll fix the module.

---

## 4. PR A: build `lab-core` and retire `envs/lab`

`lab-core` has no VM, so it is cheap to apply automatically. Start with a clean branch:

```powershell
git switch main
git pull
git switch -c lab/split-core-ephemeral
```

### Step 4.1: Remove the old env

`envs/lab` has nothing deployed (you destroyed it in Week 1) and its state is empty, so delete it:

```powershell
git rm -r terraform/envs/lab
```

If you want to keep the Week 1 reference code, `vm.tf.example` and `network.tf.example` are in git history. The new files replace them.

### Step 4.2: Point CI at the new envs

Edit `.github/workflows/terraform.yml`. In the **plan** job, change the matrix:

```yaml
      matrix:
        env: [guardrails, lab-core]
```

In the **apply** job:

```yaml
      matrix:
        env: [guardrails, lab-core]
```

Why this works with no other change: your `init` step builds the state key as `${{ matrix.env }}/terraform.tfstate`, so `lab-core` automatically uses `lab-core/terraform.tfstate`, and the working directory is `terraform/envs/${{ matrix.env }}`.

Also make CI check module formatting. Your `fmt` step runs inside each env folder, so it never looks at `terraform/modules`. Add this step to the **plan** job, right after the existing `fmt` step:

```yaml
      - name: fmt (modules)
        if: matrix.env == 'guardrails'
        working-directory: terraform
        run: terraform fmt -check -recursive modules
```

The `if` keeps it from running once per env.

Finally, point the manual workflow at the ephemeral env. In `.github/workflows/terraform-lab-dispatch.yml` change two things: the `working-directory` value to `terraform/envs/lab-ephemeral`, and the init flag `-backend-config="key=lab/terraform.tfstate"` to `-backend-config="key=lab-ephemeral/terraform.tfstate"`. The file name stays the same.

Lint, then commit:

```powershell
actionlint
git add .github terraform docs
git status
git commit -m "lab: split into lab-core (permanent) and lab-ephemeral; add tags/resource-group/linux-vm modules; lifecycle ADR"
```

### Step 4.3: Open the PR

**Do not add `lab-ephemeral` to the CI plan matrix yet.** Its plan looks up `lab-core`'s subnet, which doesn't exist until this PR is applied, so that plan would fail. That is why the ephemeral env gets its own PR.

```powershell
git push -u origin lab/split-core-ephemeral
gh pr create --fill
gh pr checks --watch
```

**You should see:**

- The `plan` check for `lab-core` shows `Plan: 11 to add` (resource group, 2 VNets, 2 subnets, 2 peerings, NSG, NSG association, route table, route table association).
- `fmt (modules)` passes. If it fails, run `terraform fmt -recursive terraform` locally and push the result.
- `lab-ephemeral` is in the repo but not planned yet. That's expected.

### Step 4.4: Merge and verify

Make sure `policy_enforce` for the lifecycle policy is still `false`, so the new group's tags are checked in audit mode only. Merge:

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
gh run list --limit 2
```

**You should see:** the push run applying `guardrails` and `lab-core`. Then:

```powershell
az network vnet list --resource-group rg-lab-core-net --query "[].name" -o tsv
az group show --name rg-lab-core-net --query tags
```

**You should see:** `vnet-hub` and `vnet-spoke1`, and a tag block with `lifecycle` set to `permanent`.

---

## 5. PR B: add `lab-ephemeral` and press the button

```powershell
git switch -c lab/ephemeral-ci
```

In `.github/workflows/terraform.yml`, add `lab-ephemeral` to the **plan** matrix only (not the apply matrix):

```yaml
      matrix:
        env: [guardrails, lab-core, lab-ephemeral]
```

The `apply` matrix stays `[guardrails, lab-core]`. That one rule is what keeps the VM from deploying on merge.

```powershell
actionlint
git add .github
git commit -m "ci: plan lab-ephemeral on PRs (apply stays manual)"
git push -u origin lab/ephemeral-ci
gh pr create --fill
gh pr checks --watch
```

**You should see:** the `lab-ephemeral` plan with **4 to add** (resource group, NIC, VM, shutdown schedule). This works because the subnet it looks up now exists.

Merge, then use the button:

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
gh workflow run terraform-lab-dispatch.yml --ref main -f action=apply
gh run watch
```

Verify:

```powershell
az resource list --resource-group rg-lab-eph-compute --query "[].{name:name, type:type}" -o table
az group show --name rg-lab-eph-compute --query tags
```

**You should see:** the VM, its NIC and the shutdown schedule, and `lifecycle` set to `ephemeral`.

Now the part that proves the split:

```powershell
gh workflow run terraform-lab-dispatch.yml --ref main -f action=destroy
gh run watch
az network vnet list --resource-group rg-lab-core-net --query "[].name" -o tsv
```

**You should see:** the destroy finishing, and **the VNets still there.** That is the whole point: compute is gone and the network is untouched.

---

## 6. What's next (answer these two)

1. **Scheduled destroy cadence:** Friday night, or nightly? (Nightly is safer once AKS arrives in Week 4. A `LAB_KEEP_UNTIL` repo variable can pause it.)
2. **Tag sweeper:** a second scheduled job that deletes resource groups tagged `lifecycle=ephemeral` that Terraform doesn't know about (your CLI test groups, for example). Include it, or wait?

Once you answer, I'll write the scheduled workflow and the sweeper, and add the issue-checklist updates.

## Checklist

- [ ] ADR 0002 accepted with your thresholds
- [ ] Existing groups tagged (`tfstate`, `NetworkWatcherRG`)
- [ ] Lifecycle policy in the initiative (4 members), audit first
- [ ] `terraform validate` passes for `lab-core` and `lab-ephemeral`
- [ ] `lab-core` applied by merge; `rg-lab-core-net` tagged `permanent`
- [ ] `lab-ephemeral` applied by button, destroyed by button, VNets survive
- [ ] You can say in one sentence why `lifecycle_class` isn't named `lifecycle`
