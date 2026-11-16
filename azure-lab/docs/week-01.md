# Week 1 (Nov 16-22): Azure foundation

**Result:** remote Terraform state, a budget alert, GitHub Actions deploying with OIDC (no stored secrets), and a hub-spoke network with an NSG and UDR that you verified from the effective routes.

1 hour a day. If a day runs long, finish it Saturday morning; don't steal from the next day. Tools were installed in Week 0.

Replace `<owner>` with your GitHub username and `<sa>` with your state storage account name.

---

## Mon: Kubernetes drills (exam-style, timed)

**Goal:** speed and accuracy with `kubectl`, from bash on the node.

```bash
ssh pi-node1
```

Do each against the clock, using only `kubectl explain`, `--help`, and the Kubernetes docs (one tab):

1. Create a Deployment `web` (nginx, 3 replicas) and expose it as a ClusterIP Service on port 80. **Target: 90 seconds.** Generate YAML with `k create deploy web --image=nginx --replicas=3 $do > web.yaml`.
2. Write a Pod with CPU/memory requests and limits and a `nodeSelector` for `kubernetes.io/hostname=pi-node2`. **5 min.**
3. In namespace `lab`: default-deny all ingress, then allow only pods labelled `app=client` to reach `app=web` on port 80. Test with two throwaway pods (`k run test --rm -it --image=busybox -- wget -qO- -T2 web`). **8 min.**
4. `k cordon pi-node3`, `k drain pi-node3 --ignore-daemonsets --delete-emptydir-data`, confirm pods moved, `k uncordon pi-node3`. **3 min.**
5. Get all pods sorted by creation time with custom columns, using `-o custom-columns` or `--sort-by`. **3 min.**

**Done when:** you can do 1 and 4 without looking anything up. Log your times in `LEARNING.md`.

---

## Tue: remote state storage

**Goal:** a state backend that needs no keys and keeps history.

```powershell
az login
az account list -o table
az account set --subscription "<your-subscription-name-or-id>"

$loc = "eastus"
$rg  = "rg-lab-tfstate"
$sa  = "stlabtfstate" + (Get-Random -Maximum 99999)    # globally unique, lowercase letters/digits, max 24 chars
$sa                                                    # write this down

az group create -n $rg -l $loc
az storage account create -n $sa -g $rg -l $loc --sku Standard_LRS --kind StorageV2 `
  --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false
az storage account blob-service-properties update --account-name $sa -g $rg --enable-versioning true

$me   = az ad signed-in-user show --query id -o tsv
$said = az storage account show -n $sa -g $rg --query id -o tsv
az role assignment create --assignee-object-id $me --assignee-principal-type User `
  --role "Storage Blob Data Contributor" --scope $said
```

Role assignments can take a couple of minutes to take effect. Then:

```powershell
az storage container create -n tfstate --account-name $sa --auth-mode login
```

If that says authorization failed, wait two minutes and retry.

**Why these flags:** shared-key access is off, so state can only be reached with Entra identities and RBAC. Versioning gives you history if state is ever damaged.

**Done when:** `az storage container show -n tfstate --account-name $sa --auth-mode login --query name -o tsv` prints `tfstate`.

---

## Wed: GitHub OIDC (no secrets)

**Goal:** GitHub Actions authenticates to Azure with short-lived tokens. No client secret exists anywhere.

```powershell
$sub = az account show --query id -o tsv
$app = az ad app create --display-name "gh-azure-lab" --query appId -o tsv
az ad sp create --id $app | Out-Null

# Trust two GitHub contexts: pull requests, and the main branch
$issuer = "https://token.actions.githubusercontent.com"
$aud    = @("api://AzureADTokenExchange")

@{ name="gh-pr";   issuer=$issuer; subject="repo:<owner>/azure-lab:pull_request";        audiences=$aud } | ConvertTo-Json | Set-Content fic-pr.json
@{ name="gh-main"; issuer=$issuer; subject="repo:<owner>/azure-lab:ref:refs/heads/main"; audiences=$aud } | ConvertTo-Json | Set-Content fic-main.json

az ad app federated-credential create --id $app --parameters "@fic-pr.json"
az ad app federated-credential create --id $app --parameters "@fic-main.json"
Remove-Item fic-*.json

# Permissions: Contributor on this sandbox subscription, plus access to state
az role assignment create --assignee $app --role Contributor --scope "/subscriptions/$sub"
$said = az storage account show -n <sa> -g rg-lab-tfstate --query id -o tsv
az role assignment create --assignee $app --role "Storage Blob Data Contributor" --scope $said
```

Store the non-secret settings as GitHub repository variables:

```powershell
gh variable set AZURE_CLIENT_ID            --body $app
gh variable set AZURE_TENANT_ID            --body (az account show --query tenantId -o tsv)
gh variable set AZURE_SUBSCRIPTION_ID      --body $sub
gh variable set TFSTATE_RG                 --body rg-lab-tfstate
gh variable set TFSTATE_STORAGE_ACCOUNT    --body <sa>
gh variable set BUDGET_ALERT_EMAILS        --body '["you@example.com"]'
```

**Done when:** `az ad app federated-credential list --id $app -o table` shows both credentials, and `gh variable list` shows six variables.

**Think about it:** Contributor on the whole subscription is fine for a personal sandbox but too broad for real work. Add a note to a new ADR (`docs/adr/0002-ci-identity.md`) on how you'd split plan (read-only) and apply (write) into two identities, and do it in Week 3 when you meet Azure Policy.

---

## Thu: Terraform and the pipeline

**Goal:** apply the budget guardrail locally, then get CI planning on pull requests.

### Part 1: the guardrail (30 min)

```powershell
cd terraform\envs\guardrails
Copy-Item terraform.tfvars.example terraform.tfvars      # set subscription_id and your email
Copy-Item backend.hcl.example backend.hcl                # set storage_account_name
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

Confirm it in the portal: Cost Management + Billing → Budgets.

### Part 2: CI (30 min)

```powershell
cd ..\..\..
git mv .github/workflows/terraform.yml.example .github/workflows/terraform.yml
git checkout -b ci/terraform
git add -A; git commit -m "ci: terraform plan/apply with OIDC"; git push -u origin ci/terraform
gh pr create --fill
gh pr checks --watch
```

The `lab` env has an empty `main.tf` apart from a resource group; its plan should show one resource to create. Merge the PR and watch the apply job run on `main`.

If the first run fails, the error text almost always names the missing variable or role. Check the federated credential subject (`repo:<owner>/azure-lab:...`) matches your exact repo name.

**Done when:** a green plan on the PR and a green apply on `main`.

**Stretch:** add `tflint` and `checkov` steps to the plan job.

---

## Fri: hub-spoke, NSG, UDR

**Goal:** build and verify a small hub-spoke network.

### Part 1: write it yourself (20 min)

In `terraform/envs/lab/`, create `network.tf` with:
- hub VNet `10.60.0.0/16` with one subnet `10.60.1.0/24`
- spoke VNet `10.61.0.0/16` with one subnet `10.61.1.0/24`
- peering **in both directions** (the classic mistake is one direction only)

Use the azurerm docs. Then compare with `network.tf.example` (the reference also has the NSG and route table).

### Part 2: NSG, UDR, test VM (25 min)

Add the NSG (deny inbound from Internet, allow SSH only from the hub subnet) and a route table sending `0.0.0.0/0` to `10.60.1.4` (a stand-in for a future firewall). Rename `vm.tf.example` to `vm.tf` for a small test VM in the spoke, and put `admin_ssh_public_key` in your `terraform.tfvars`.

```powershell
cd terraform\envs\lab
Copy-Item terraform.tfvars.example terraform.tfvars      # fill in values
Copy-Item backend.hcl.example backend.hcl                # set storage_account_name
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

### Part 3: verify (15 min)

```powershell
# Peering must say Connected in BOTH directions
az network vnet peering list -g rg-lab-net --vnet-name vnet-hub    -o table
az network vnet peering list -g rg-lab-net --vnet-name vnet-spoke1 -o table

# What routes does the VM actually use?
az network nic show-effective-route-table -g rg-lab-net -n nic-spoke1-vm -o table

# Run a command inside the VM without any inbound access
az vm run-command invoke -g rg-lab-net -n vm-spoke1-test --command-id RunShellScript `
  --scripts "curl -m 5 -sI https://example.com || echo 'blocked (expected: next hop does not exist)'"
```

You should see `0.0.0.0/0` with next hop type `VirtualAppliance` and address `10.60.1.4`, and the curl should fail. That blackhole is the whole point: it shows how a UDR overrides the default internet route, which is how you force traffic through a firewall.

### Part 4: clean up and review (5 min)

```powershell
terraform destroy
```

Then write the Week 1 entry in `LEARNING.md`:
- What shipped?
- What broke, and how did I find it?
- Next week: Azure Policy as code.

**Done when:** you can explain, without notes, why peering is non-transitive and what the effective route table showed you.

---

## Week 1 checklist

- [ ] Mon: five kubectl drills, times logged
- [ ] Tue: state storage account with versioning, keyless access
- [ ] Wed: OIDC app, two federated credentials, six repo variables
- [ ] Thu: budget applied; green plan on PR; green apply on main
- [ ] Fri: hub-spoke verified; lab env destroyed; LEARNING.md entry
