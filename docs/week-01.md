# Week 1 (Nov 16-22): Azure foundation

**Result:** remote Terraform state, a budget alert, GitHub Actions deploying with OIDC (no stored secrets), and a hub-spoke network with an NSG and UDR that you verified from the effective routes.

1 hour a day. If a day runs long, finish it Saturday morning; don't steal from the next day. Tools were installed in Week 0.

Replace `<owner>` with your GitHub username and `<sa>` with your state storage account name.

---

## Mon: Kubernetes drills (guided)

**How Mondays work in Weeks 1-3:** each drill walks you through what you're building, the commands, what you should see, and why. Do each drill guided once, then once from memory. **No timer yet.** From Week 4, Mondays open with a timed replay of earlier drills.

**One hour is enough for drills 1-3.** Drills 4 and 5 can roll into Friday or next Monday. One drill you understand beats five you rushed.

Keep [k8s-reference.md](k8s-reference.md) open in a browser tab.

### Setup (once, 5 min)

```bash
ssh pi-node1
```

On the node:

```bash
# 1. Make vim indent YAML with 2 spaces
cat >> ~/.vimrc <<'EOF'
set expandtab
set tabstop=2
set shiftwidth=2
set number
EOF

# 2. A namespace just for drills, set as your default
k create ns drills
k config set-context --current --namespace=drills
k config view --minify | grep namespace      # should print: namespace: drills

# 3. A folder for your YAML files
mkdir -p ~/drills && cd ~/drills
```

**Why a namespace:** cleanup is one command, and setting the namespace with `set-context` is how many exam tasks start.

**vim in 30 seconds:**
- `vi file.yaml` opens the file.
- Press `i` to start typing and `Esc` to stop.
- `:wq` then Enter saves and quits. `:q!` quits without saving.
- `dd` deletes a line and `u` undoes.

If you'd rather, `nano file.yaml` is fine for now (Ctrl+O saves, Ctrl+X exits).

---

### Drill 1: Deployment + ClusterIP Service

**Goal:** 3 nginx pods behind one stable internal address.

**1. Generate the YAML and read it**
```bash
k create deploy web --image=nginx --replicas=3 $do > web.yaml
cat web.yaml
```
`$do` means `--dry-run=client -o yaml`: print the YAML, create nothing. In the file, find `replicas: 3` and the label `app: web`. The label appears on the Deployment, in `selector.matchLabels` and on the pod `template`. The selector and the template labels **must match**; that's how the Deployment knows which pods are its own.

**2. Create it and check it**
```bash
k apply -f web.yaml
k get deploy web                    # READY 3/3
k get pods -l app=web -o wide       # 3 pods Running, spread over nodes
```
`-l app=web` means "only pods carrying this label".

**3. Expose it**
```bash
k expose deploy web --port=80 --target-port=80
k get svc web                       # TYPE ClusterIP, an address like 10.43.x.x
```
- ClusterIP is the default Service type. It's a stable IP and DNS name that only works **inside** the cluster.
- `--port` is the port the Service listens on, and `--target-port` is the container's port.

**4. Prove the Service found the pods**
```bash
k get endpointslices -l kubernetes.io/service-name=web
```
You should see 3 IPs matching the pods. **No IPs means the Service's selector doesn't match the pods' labels**, the most common Service bug.

**5. Test from inside the cluster**
```bash
k run test --rm -it --image=busybox --restart=Never -- wget -qO- web
```
nginx HTML means it works. The name `web` resolves because CoreDNS gives every Service a name (`web.drills.svc.cluster.local`), and inside the same namespace the short name `web` is enough.

**6. Clean up, then repeat steps 1-5 from memory**
```bash
k delete deploy,svc web
```
Stuck? `k create deploy -h` and `k expose -h` show examples.

**You've got it when** you can explain why the Service found the pods (the labels match the selector).

---

### Drill 2: Pod with requests, limits and a nodeSelector

**Goal:** one pod that reserves a set amount of CPU and memory, can't use more than a cap, and must run on pi-node2.

**1. Generate the YAML and open it**
```bash
k run sized --image=nginx $do > sized.yaml
vi sized.yaml
```

**2. Edit the `spec:` section to look like this**

Add `nodeSelector` and fill in `resources`. Leave the other lines alone.
```yaml
spec:
  nodeSelector:
    kubernetes.io/hostname: pi-node2
  containers:
  - image: nginx
    name: sized
    resources:
      requests:
        cpu: 100m
        memory: 64Mi
      limits:
        cpu: 250m
        memory: 128Mi
```
The generated file has `resources: {}`. **Replace that line**, don't add a second `resources`.

What the values mean:
- `100m` is 0.1 of a CPU core. `Mi` is mebibytes.
- **requests:** what the scheduler reserves when picking a node.
- **limits:** a hard cap. A container over its CPU limit gets slowed down. One over its memory limit gets killed (`OOMKilled`).

Where did `kubernetes.io/hostname` come from? Every node carries labels:
```bash
k get nodes --show-labels
```

**3. Apply it and check it**
```bash
k apply -f sized.yaml
k get pod sized -o wide                                    # NODE = pi-node2
k describe pod sized | grep -A6 -i limits
k get pod sized -o jsonpath='{.status.qosClass}{"\n"}'     # Burstable
```
The **QoS class** depends on requests and limits:
- **Guaranteed:** requests equal limits for everything.
- **Burstable:** some requests set, as here.
- **BestEffort:** nothing set. When a node runs short of memory, BestEffort pods are evicted first.

**4. Break it on purpose**
```bash
k delete pod sized
sed -i 's/pi-node2/pi-node9/' sized.yaml
k apply -f sized.yaml
k get pod sized                     # Pending
k describe pod sized | tail -5      # Events: "didn't match Pod's node affinity/selector"
```
This is how to read **any** Pending pod: run `describe` and read the Events at the bottom.

Why delete first? Most pod fields can't be changed on a running pod. `k replace --force -f sized.yaml` does the delete and re-create in one step.

**5. Clean up**
```bash
k delete pod sized $now
```
`$now` means `--force --grace-period 0`: delete immediately. Fine for drills, but don't use it on real workloads.

---

### Drill 3: NetworkPolicy (default deny, then allow one client)

**Goal:** in namespace `lab`, block all incoming pod traffic, then allow only pods labelled `app=client` to reach `app=web` on port 80.

K3s has a built-in network policy controller, so policies are actually enforced here. Some network plugins ignore policies completely, so a policy can look correct and do nothing. On AKS you choose the policy engine when you create the cluster.

**1. Set up a target**
```bash
k create ns lab
k -n lab create deploy web --image=nginx
k -n lab expose deploy web --port=80
k -n lab get pods,svc
```

**2. Baseline: everything is allowed**

Start two test pods that stay running, so the policy controller has time to register them, and you can rerun tests with `exec`:
```bash
k -n lab run client --image=busybox --labels=app=client -- sleep 3600
k -n lab run other  --image=busybox --labels=app=other  -- sleep 3600
k -n lab wait --for=condition=Ready pod/client pod/other

k -n lab exec client -- wget -qO- -T2 web
k -n lab exec other  -- wget -qO- -T2 web
```
Both print HTML. `-T2` means give up after 2 seconds.

**Why not `run --rm`?** A throwaway pod runs `wget` within a second of starting, which can be before the policy controller knows the pod exists. In the allow test, the "allowed" client then gets rejected anyway.

**3. Default deny for incoming traffic**

`vi deny.yaml`:
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
  namespace: lab
spec:
  podSelector: {}
  policyTypes:
  - Ingress
```
- `podSelector: {}` means every pod in the namespace.
- Listing `Ingress` with no `ingress:` rules means nothing is allowed in.

```bash
k apply -f deny.yaml
```
Re-run both `exec` tests from step 2. Both should now fail. On K3s you may see `Connection refused` rather than `download timed out`; either means blocked.

**4. Allow only the client**

`vi allow.yaml`:
```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-client-to-web
  namespace: lab
spec:
  podSelector:
    matchLabels:
      app: web
  policyTypes:
  - Ingress
  ingress:
  - from:
    - podSelector:
        matchLabels:
          app: client
    ports:
    - protocol: TCP
      port: 80
```
```bash
k apply -f allow.yaml
k -n lab describe netpol            # the rules in plain English
```
Re-run the `exec` tests. `client` gets HTML, and `other` is blocked.

**5. How it works**
- **Policies only add permissions.** Once any policy selects a pod, that pod's traffic in that direction is denied unless some policy allows it. That's why the allow works alongside the deny-all.
- **Classic trap:** if you also deny **Egress**, pods can't reach DNS (port 53 on kube-dns in `kube-system`), and every name lookup fails. Many exam tasks hinge on remembering to allow it.
- **The docs page** for Network Policies has a "Default policies" section with these deny-all YAMLs, ready to copy.

**6. Clean up**
```bash
k delete ns lab
```

---

### Drill 4: Cordon, drain, uncordon

**Goal:** empty a node safely for maintenance, then put it back. This is step 1 of every node upgrade, including the CKA's `kubeadm upgrade` tasks.

**1. Something to move**
```bash
k create deploy web --image=nginx --replicas=6
k get pods -o wide                  # spread over the 3 nodes
```

**2. Cordon: no new pods**
```bash
k cordon pi-node3
k get nodes                         # pi-node3: Ready,SchedulingDisabled
```
Pods already on the node keep running. Cordon only stops new ones from landing there.

**3. Drain: evict what's there**
```bash
k drain pi-node3 --ignore-daemonsets --delete-emptydir-data
```
- `--ignore-daemonsets`: DaemonSet pods run on every node and can't move, so drain needs permission to skip them.
- `--delete-emptydir-data`: an `emptyDir` volume dies with its pod, so drain needs you to accept that.
- **An error about a pod "not managed by a controller"** means a bare pod that would be gone for good. `--force` deletes it anyway; look at what it is first.
- **If drain hangs on "would violate the pod's disruption budget"**, a PodDisruptionBudget is protecting that app.

```bash
k get pods -o wide                          # no web pods on pi-node3
k get pods -A -o wide | grep pi-node3       # only DaemonSet pods remain
```

**4. Uncordon**
```bash
k uncordon pi-node3
k get pods -o wide                  # nothing moved back (your Week 0 lesson)
k rollout restart deploy web        # re-spread
```

**5. Clean up**
```bash
k delete deploy web
```

---

### Drill 5: Getting exactly the output you're asked for

**Goal:** pull specific fields out of `kubectl`. Exam tasks often say "write X to a file".

**1. Sort**
```bash
k get pods -A --sort-by=.metadata.creationTimestamp
```

**2. Find a field's path**
```bash
k get pods -n kube-system -l k8s-app=kube-dns -o yaml | less
```
The path is every heading above the field, joined with dots: `.metadata.name`, `.spec.nodeName`, `.status.podIP`. Press `q` to leave `less`. `k explain pod.spec` describes the fields too.

**3. Custom columns**
```bash
k get pods -A -o custom-columns=NAME:.metadata.name,NS:.metadata.namespace,NODE:.spec.nodeName,IP:.status.podIP
```

**4. jsonpath**
```bash
k get nodes -o jsonpath='{.items[*].metadata.name}{"\n"}'
k get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}'
```
- `.items[*]` means every object in the list.
- `{range ...}{end}` loops, printing one line per object.

**5. Exam style: write the answer to a file**
```bash
k get nodes -o jsonpath='{.items[*].metadata.name}' > ~/drills/node-names.txt
cat ~/drills/node-names.txt
```
The kubectl Quick Reference page has a jsonpath section to copy from.

---

### When all five are done

```bash
k config set-context --current --namespace=default
k delete ns drills
```
If you're leaving drills 4-5 for later, keep the namespace.

Add a line to `LEARNING.md`: which drills you did and what confused you. Confusion is the useful part to write down.

**Done when:** each drill has been done guided once and from memory once (any speed), and you can say in one sentence each what these do:
- a Service selector
- requests vs limits
- a default-deny policy
- `drain`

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

- [x ] Mon: drills 1-5 guided, then once each from memory (4-5 can spill into Friday)
- [x ] Tue: state storage account with versioning, keyless access
- [x ] Wed: OIDC app, two federated credentials, six repo variables
- [ x] Thu: budget applied; green plan on PR; green apply on main
- [x ] Fri: hub-spoke verified; lab env destroyed; LEARNING.md entry
