# Week 4 (2026-12-07 to 2026-12-11): F5 ingress, hub NVA, private AKS, Prometheus + Grafana

Time: 1 hour a day, up to 1.5 on Thursday. Core is the week. Overflow may slide into Week 5 without guilt. A long Thursday build spills into the weekend hour, never into Tue/Wed study.

Rewritten on Tuesday 2026-12-08 after the Tuesday build. Monday and Tuesday are recorded as done; Wednesday through Friday are the plan, with Wednesday written as a full walkthrough.

## Status

| Day | Plan | Status |
|---|---|---|
| Mon | F5 NGINX Ingress Controller beside Traefik | Done. Merged as PR #45 (controller 2.9.1). |
| Tue | AZ-700 core networking | Done, and changed: built a hub NVA instead of a study-only day. ADR 0004 written. |
| Wed | SC-500 identity + private AKS in Terraform | Next. Full walkthrough below. |
| Thu | Prometheus + Grafana on the Pi | Gate cleared (node1 rejoined 2026-12-05). Outline below; full walkthrough Wednesday night. |
| Fri | Integration, AKS apply/destroy proof, AZ-700 study | Outline below. |

## What changed from the original plan

- Tuesday was study plus a route break drill. The VM the drill needed lives in `lab-ephemeral`, so it is destroyed nightly, and the route pointed at an NVA that did not exist. Tuesday became a build day: create the NVA first, then break a path that actually works.
- AKS networking changed. The cluster gets its own subnet in `lab-core`, Option A egress for the first build, and Option B (egress through the NVA) as a documented test area. See `docs/adr/0004-aks-network-design.md`.
- Friday now carries the heavier study load, as requested.

## Versions (checked 2026-12-08)

- AKS: `az aks get-versions --location eastus -o table` shows 1.37.1 as the newest and 1.36.5 as the newest 1.36 patch. Wednesday pins **1.36.5**: one minor behind the newest, with a mature patch and an upgrade path to 1.37 to practice later.
- azurerm: lock file in `lab-ephemeral` has **4.81.0** with constraint `~> 4.0`. No provider upgrades this week.
- F5 NGINX Ingress Controller: 2.9.1 deployed Monday.
- Prometheus and Grafana charts: NOT pinned yet. Search results disagreed on current versions. Thursday step 1 reads them straight from the registry (commands in the Thursday section). Note that the Grafana chart moved: the community chart now lives at `oci://ghcr.io/grafana-community/helm-charts/grafana`, and the old `grafana.github.io` repo is deprecated. The Prometheus chart is `oci://ghcr.io/prometheus-community/charts/prometheus`.

## Monday: Kubernetes and ingress (DONE)

- F5 NGINX Ingress Controller deployed beside Traefik with its own IngressClass, scoped by namespace label, behind a NodePort.
- Log your own notes in `docs/learning/week-04.md`. Nothing else to do here.

## Tuesday: AZ-700 core networking + hub NVA (DONE, plus two loose ends)

What was built:

- `vm-hub-nva` in `lab-ephemeral`: static IP 10.60.1.4 in `snet-hub-mgmt`, NIC IP forwarding on, `net.ipv4.ip_forward=1`, and an iptables MASQUERADE rule for 10.61.1.0/24 (via cloud-init). `rt-spoke1`'s default route now points at something that answers.
- Proof: the spoke VM's `curl ifconfig.me` returns the NVA's public IP.

What broke and why (this is the lesson):

- `ip_forwarding_enabled = true` was missing from the module call. SYN reached the NVA, was NAT'd, the reply came back, the NVA forwarded it, and the spoke never received it. Azure drops a NIC's outgoing packets whose source is not the NIC's own address unless IP forwarding is enabled on the NIC.
- Suspects ruled out in order: next hop (control plane), spoke NSG (temporary allow rule, effective rules), the spoke's own firewall and `rp_filter` (INPUT counters), the NVA's sysctl and NAT counters, a packet capture on the NVA.

The route drill is done: with the route set to `None`, internet traffic from the spoke died while hub-spoke traffic kept working, because the peering routes are more specific than `0.0.0.0/0`. The update command has to clear the next-hop IP in the same request (`--next-hop-type None --remove nextHopIpAddress`).

Loose end to close:

1. In `terraform/envs/lab-ephemeral/main.tf`, `module "vm_hub_nva"` must contain `ip_forwarding_enabled = true`. Then `terraform plan` shows no change for the NIC.

Decided: ADR 0004 (dedicated AKS node subnet, classic private cluster, Option A first, Option B as test area).

Files from Tuesday:
```
git add docs/adr/0004-aks-network-design.md terraform/envs/lab-ephemeral/main.tf terraform/envs/lab-ephemeral/data.tf
```

## Wednesday: SC-500 identity + private AKS in Terraform (60 to 75 min)

Goal: a private AKS cluster in `lab-ephemeral` on its own subnet in `lab-core`, with Entra ID admin group, local accounts disabled, workload identity on, and a private API you can only reach from linked VNets. Nodes bill hourly, so build, verify, and let the nightly destroy remove it (or destroy Friday).

Split of the hour:

- 20 min study (SC-500 identity), list at the bottom of this section.
- 40 to 50 min build. The AKS create itself takes several minutes, so study while it runs.

### Gotchas to know before you start

- **Role assignments need more than Contributor.** Your CI identity is Contributor on the subscription. Contributor cannot create role assignments, and this build creates three. Apply from your PC with your own credentials this one time. Longer term this is a Roadmap item: give CI a narrowly scoped role, or split role assignments into their own env. Do not widen CI to Owner for this.
- **The Entra group is created with the CLI**, because the `azuread` provider is not in your lock file and I do not want to add a provider this week.
- **Apply order:** `lab-core` first (subnet, NSG, private DNS zone), then `lab-ephemeral` (cluster). The cluster reads the subnet and zone with data sources, so they must exist.
- **Possible policy denial.** Azure Policy (lab-baseline) may deny something, for example a missing tag on the AKS node resource group. If it does, that is the lesson: read the denial text, fix the code, and tell me what it said.
- **Node size.** `Standard_B2s` is the cheap choice for a one-node lab pool. If Azure says the size is unavailable or over quota, change the `aks_vm_size` default and tell me.
- **No HA.** One node means one system node pool replica. That is fine for a lab and not something to copy to production.

### Step 1: create the Entra admin group (CLI, once)

```powershell
az ad group create --display-name grp-lab-aks-admins --mail-nickname grp-lab-aks-admins --query id -o tsv
$me = az ad signed-in-user show --query id -o tsv
az ad group member add --group grp-lab-aks-admins --member-id $me
az ad group show --group grp-lab-aks-admins --query id -o tsv
```

- Predict: first command prints a GUID, the member add prints nothing, the last command prints the same GUID.
- That GUID is not a password, but keep it out of git. It goes into the git-ignored `terraform.tfvars` in `lab-ephemeral` in Step 5.

### Step 2: lab-core, add data sources

Append to `terraform/envs/lab-core/data.tf`:

```hcl
data "azurerm_resource_group" "net" {
  name = "rg-lab-core-net"
}

data "azurerm_virtual_network" "hub" {
  name                = "vnet-hub"
  resource_group_name = data.azurerm_resource_group.net.name
}

data "azurerm_virtual_network" "spoke1" {
  name                = "vnet-spoke1"
  resource_group_name = data.azurerm_resource_group.net.name
}
```

These look up things `lab-core` already created, so this works. If you prefer, swap them for direct references to your existing resources in `network.tf`.

### Step 3: lab-core, new file for the AKS network pieces

Create `terraform/envs/lab-core/aks-network.tf`:

```hcl
# AKS network pieces that must survive the nightly destroy (ADR 0004).

resource "azurerm_subnet" "spoke1_aks" {
  name                 = "snet-spoke1-aks"
  resource_group_name  = data.azurerm_resource_group.net.name
  virtual_network_name = data.azurerm_virtual_network.spoke1.name
  address_prefixes     = ["10.61.3.0/24"]
}

resource "azurerm_network_security_group" "spoke1_aks" {
  name                = "nsg-spoke1-aks"
  location            = data.azurerm_resource_group.net.location
  resource_group_name = data.azurerm_resource_group.net.name
  tags                = module.tags.tags
}

resource "azurerm_subnet_network_security_group_association" "spoke1_aks" {
  subnet_id                 = azurerm_subnet.spoke1_aks.id
  network_security_group_id = azurerm_network_security_group.spoke1_aks.id
}

resource "azurerm_private_dns_zone" "aks" {
  name                = "privatelink.eastus.azmk8s.io"
  resource_group_name = data.azurerm_resource_group.net.name
  tags                = module.tags.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "aks_hub" {
  name                  = "link-hub"
  resource_group_name   = data.azurerm_resource_group.net.name
  private_dns_zone_name = azurerm_private_dns_zone.aks.name
  virtual_network_id    = data.azurerm_virtual_network.hub.id
  tags                  = module.tags.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "aks_spoke1" {
  name                  = "link-spoke1"
  resource_group_name   = data.azurerm_resource_group.net.name
  private_dns_zone_name = azurerm_private_dns_zone.aks.name
  virtual_network_id    = data.azurerm_virtual_network.spoke1.id
  tags                  = module.tags.tags
}
```

- **One thing to check:** I wrote `module.tags.tags` for the tags, matching how `lab-ephemeral` uses a `tags` module. Open `network.tf` and see how its resources set `tags`. If `lab-core` does it differently (for example `local.tags`), use that expression instead. `terraform validate` will tell you.
- The NSG has no custom rules on purpose. Azure's default rules allow what AKS needs. Adding the "deny inbound from Internet" rule from `nsg-spoke1-app` is a separate experiment for after the cluster works.
- The zone name must match the region. `eastus` is your `var.location` default.

Then in `terraform/envs/lab-core`:

```powershell
terraform fmt
terraform validate
terraform plan
```

- Predict: **6 to add, 0 to change, 0 to destroy** (subnet, NSG, association, zone, two links). Anything to change or destroy means something drifted, and you should stop and read it.

Apply it:

```powershell
terraform apply
```

- Predict: zone and links take under a minute; everything else is seconds.

### Step 4: lab-ephemeral, new data sources

Append to `terraform/envs/lab-ephemeral/data.tf`:

```hcl
data "azurerm_subnet" "spoke1_aks" {
  name                 = "snet-spoke1-aks"
  virtual_network_name = "vnet-spoke1"
  resource_group_name  = "rg-lab-core-net"
}

data "azurerm_private_dns_zone" "aks" {
  name                = "privatelink.eastus.azmk8s.io"
  resource_group_name = "rg-lab-core-net"
}
```

### Step 5: lab-ephemeral, variables

Append to `terraform/envs/lab-ephemeral/variables.tf`:

```hcl
variable "aks_admin_group_object_id" {
  type        = string
  description = "Object ID of the Entra group that gets cluster-admin on the AKS cluster."
}

variable "aks_kubernetes_version" {
  type        = string
  default     = "1.36.5"
  description = "AKS Kubernetes version, pinned from az aks get-versions on 2026-12-08."
}

variable "aks_vm_size" {
  type        = string
  default     = "Standard_B2s"
  description = "VM size for the single system node."
}

variable "aks_outbound_type" {
  type        = string
  default     = "loadBalancer"
  description = "AKS egress type. loadBalancer is Option A in ADR 0004. userDefinedRouting is Option B and needs a route table on the AKS subnet first."

  validation {
    condition     = contains(["loadBalancer", "userDefinedRouting"], var.aks_outbound_type)
    error_message = "aks_outbound_type must be loadBalancer or userDefinedRouting."
  }
}
```

In your git-ignored `terraform/envs/lab-ephemeral/terraform.tfvars`, add one line with the GUID from Step 1:

```hcl
aks_admin_group_object_id = "<the GUID from Step 1>"
```

Append this to `terraform/envs/lab-ephemeral/terraform.tfvars.example` (this one IS committed, with a fake value):

```hcl
aks_admin_group_object_id = "00000000-0000-0000-0000-000000000000"
```

### Step 6: lab-ephemeral, the cluster

Append to `terraform/envs/lab-ephemeral/main.tf`. For `resource_group_name`, `location` and `tags` I used the names I expect from your modules; if your `vm_spoke1_test` block uses different expressions, copy those instead:

```hcl
resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-aks-lab-eph"
  resource_group_name = module.rg_compute.name
  location            = module.rg_compute.location
  tags                = module.tags.tags
}

resource "azurerm_role_assignment" "aks_subnet" {
  scope                = data.azurerm_subnet.spoke1_aks.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_role_assignment" "aks_dns_zone" {
  scope                = data.azurerm_private_dns_zone.aks.id
  role_definition_name = "Private DNS Zone Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_kubernetes_cluster" "lab" {
  name                       = "aks-lab-eph"
  resource_group_name        = module.rg_compute.name
  location                   = module.rg_compute.location
  dns_prefix_private_cluster = "aks-lab-eph"
  kubernetes_version         = var.aks_kubernetes_version
  sku_tier                   = "Free"
  private_cluster_enabled    = true
  private_dns_zone_id        = data.azurerm_private_dns_zone.aks.id
  local_account_disabled     = true
  oidc_issuer_enabled        = true
  workload_identity_enabled  = true
  tags                       = module.tags.tags

  default_node_pool {
    name            = "system"
    vm_size         = var.aks_vm_size
    node_count      = 1
    vnet_subnet_id  = data.azurerm_subnet.spoke1_aks.id
    os_disk_size_gb = 32
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled     = false
    admin_group_object_ids = [var.aks_admin_group_object_id]
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.245.0.0/16"
    dns_service_ip      = "10.245.0.10"
    outbound_type       = var.aks_outbound_type
    load_balancer_sku   = "standard"
  }

  depends_on = [
    azurerm_role_assignment.aks_subnet,
    azurerm_role_assignment.aks_dns_zone,
  ]
}
```

What each part does:

- The user-assigned identity is the cluster's identity. Network Contributor on the subnet lets AKS manage its load balancer and NIC bits. Private DNS Zone Contributor lets it write the API server's record into your zone. The `depends_on` makes destroy order correct, because the roles must outlive the cluster.
- `private_cluster_enabled = true` plus a bring-your-own zone gives the classic private API from ADR 0004. The Terraform docs say a custom zone needs the Private DNS Zone Contributor role and that the cluster should depend on the assignment.
- `local_account_disabled = true` removes the shared admin kubeconfig. Access is through Entra only, through the group.
- `azure_rbac_enabled = false` with an admin group means Kubernetes RBAC: group members are cluster-admin, and nobody else is anything.
- `oidc_issuer_enabled` and `workload_identity_enabled` prepare Week 5 (Key Vault CSI with workload identity). Nothing uses them yet.
- `network_plugin_mode = "overlay"`, with CIDRs that overlap nothing, per the ADR.
- `dns_prefix_private_cluster` is required with a custom private DNS zone. If `terraform plan` complains about it, tell me the exact message.

Append to `terraform/envs/lab-ephemeral/outputs.tf`:

```hcl
output "aks_name" {
  value = azurerm_kubernetes_cluster.lab.name
}

output "aks_private_fqdn" {
  value = azurerm_kubernetes_cluster.lab.private_fqdn
}
```

### Step 7: plan, check, apply (from your PC)

```powershell
terraform fmt
terraform validate
terraform plan
```

- Predict: **4 to add** (identity, two role assignments, the cluster), 0 to change, 0 to destroy. If the plan wants to change `vm_hub_nva`, you still have the missing forwarding line from Tuesday, so fix that first.
- Predict: a private DNS zone ID and subnet ID show up as known values, because both exist.
- Apply, and read the output while it runs:

```powershell
terraform apply
```

- Predict: the identity and roles take about a minute. The cluster takes roughly 5 to 10 minutes. Study while you wait.
- If apply fails on `AuthorizationFailed` for a role assignment, you are not running as yourself. Check `az account show`.

### Step 8: verify

Check state:

```powershell
az aks show -g rg-lab-eph-compute -n aks-lab-eph --query "{state:provisioningState,version:kubernetesVersion,private:apiServerAccessProfile.enablePrivateCluster,local:disableLocalAccounts}" -o table
```

- Predict: `Succeeded`, `1.36.5`, `True`, `True`.

Reach the cluster without any network path to it. The API server is private, so your PC cannot use `kubectl` directly. `az aks command invoke` goes through Azure's control plane:

```powershell
az aks command invoke -g rg-lab-eph-compute -n aks-lab-eph --command "kubectl get nodes -o wide"
```

- Predict: one node `Ready` with an internal IP in `10.61.3.0/24`. This takes about 30 seconds (it runs a short-lived pod).
- If you get a permission error, make sure you are a member of `grp-lab-aks-admins`. Group changes can take a few minutes to reach your token.

Prove the API is private. First, get the FQDN:

```powershell
terraform output aks_private_fqdn
```

Resolve it from the spoke VM (inside a linked VNet) and from your PC (outside):

```powershell
az vm run-command invoke -g rg-lab-eph-compute -n vm-spoke1-test --command-id RunShellScript --scripts "nslookup <the fqdn>"
nslookup <the fqdn>
```

- Predict, from the spoke VM: a private `10.61.x.x` address. The zone is linked to the spoke, so Azure DNS answers.
- Predict, from your PC: no such name (NXDOMAIN or a failure). The zone name only exists inside linked VNets.

### Step 9: break it on purpose

Unlink the spoke VNet from the private zone:

```powershell
az network private-dns link vnet delete -g rg-lab-core-net -z privatelink.eastus.azmk8s.io -n link-aks-spoke1 --yes
```

- Wait a minute, then run the spoke `nslookup` again. **Predict:** it fails to resolve. The cluster is healthy, and nothing from the spoke can find its API.
- Run `az aks command invoke ... "kubectl get nodes"` again. **Predict:** it still works, because it goes through the control plane and never uses that DNS.
- Restore through Terraform, which also teaches drift:

```powershell
cd ..\lab-core
terraform plan
terraform apply
```

- Predict: plan shows **1 to add** (the link). Apply, then re-run the spoke `nslookup` and expect the private IP again.

### Step 10: commit with explicit paths

```
git add terraform/envs/lab-core/data.tf terraform/envs/lab-core/aks-network.tf terraform/envs/lab-ephemeral/data.tf terraform/envs/lab-ephemeral/variables.tf terraform/envs/lab-ephemeral/main.tf terraform/envs/lab-ephemeral/outputs.tf terraform/envs/lab-ephemeral/terraform.tfvars.example
git commit -m "Add private AKS (Overlay, Entra admin group) and its subnet, NSG and private DNS zone"
```

Do NOT add `terraform.tfvars`. It is git-ignored, and `git status` should not list it.

### Wednesday study, SC-500 identity (20 min)

Keep notes short and put them in your log:

- Three ways to give people access to AKS: Kubernetes RBAC only, Entra ID with Kubernetes RBAC (what you built), and Entra ID with Azure RBAC for Kubernetes authorization. What changes in each: where the permission lives and who can audit it.
- What `local_account_disabled` removes, and why a shared admin kubeconfig is a weak spot.
- Workload identity flow: the cluster's OIDC issuer, a federated credential on a managed identity, a Kubernetes service account annotated with the identity, and a token exchange. No secrets in pods.
- Managed identity types: system-assigned vs user-assigned. Why this build uses user-assigned (role assignments exist before the resource does, and the order is yours to control).
- Role scope: why Network Contributor is scoped to one subnet and not the resource group.

### Cost watch for Wednesday

- Control plane is on the Free tier. One small node bills by the hour. A standard load balancer and a public IP for egress are also created by the cluster. Check the Azure price page for your region and leave nothing running overnight; `lab-nightly-cleanup` removes it.
- If you want it up past tonight, set `LAB_KEEP_UNTIL` as before.

## Thursday: Build day, Prometheus + Grafana on the Pi (90 min, gated on node1, gate cleared)

Full walkthrough written Wednesday night after the versions are read from the registry. The shape:

- Step 1, pin versions. On node2:

  ```bash
  helm show chart oci://ghcr.io/prometheus-community/charts/prometheus | grep -E '^(version|appVersion):'
  helm show chart oci://ghcr.io/grafana-community/helm-charts/grafana | grep -E '^(version|appVersion):'
  ```

  Paste the output and I will pin both. Do not use the old `grafana.github.io` repo.
- Namespace `monitoring` in the YAML. Prometheus: scrape interval 60s, 7-day retention, a size limit, resource limits sized for a Pi 5 with 8 GB, PVC on the SSD. Alertmanager and pushgateway off; node-exporter and kube-state-metrics on.
- Grafana admin password in a Kubernetes Secret created by `create-secrets.sh`, never in git or chat. Prometheus as a provisioned datasource.
- Front door: Traefik Ingress `grafana.lab.internal`, with a host record on pi-gw's dnsmasq. Tailscale Ingress is optional.
- Predict: every target shows `up == 1`.
- Break it: delete a node-exporter pod, then scale kube-state-metrics to 0. Predict `up` drops to 0 for those targets within about two scrape intervals.
- Rule: Grafana alerts only on things Kuma cannot see (disk, memory). No second up/down monitor.
- Overflow: Homepage card for Grafana. Lab API 0.1.3 (`/metrics`, M+ gauges) is still the natural next step for a Grafana graph.

## Friday: Integration and study (60 min)

Study-heavy by design.

- Core: open a PR from `lab/week-04` (or your Tuesday and Wednesday branches), watch `gh pr checks --watch`.
- Core: apply the cluster through your normal path if you destroyed it, run the privacy proof again (spoke VM resolves a private IP; your PC does not), then destroy. Check the budget afterwards (`az consumption budget list`).
- Study, 30 min: AZ-700 notes. UDR vs system routes, longest prefix, NSG evaluated at the NIC independent of routing, private DNS zone links, private endpoint vs VNet integration.
- Log: 15 minutes in `docs/learning/week-04.md`. Claude gives 3 to 5 lines on request.
- Overflow: Option B test area from ADR 0004. Create `rt-spoke1-aks`, attach it to `snet-spoke1-aks` before the cluster exists, set `aks_outbound_type = "userDefinedRouting"`, apply the NVA first, then the cluster, and watch egress in a capture on the NVA.

## Open questions (carry forward)

- Why did the spoke NSG's inbound deny-Internet rule not block the NAT'd return traffic once forwarding was on? Expected stateful tracking to allow it; never confirmed.
- Does this K3s enforce NetworkPolicy? The `deny-all-netpol` scenario will be the first test.
- Re-run the node1 fsync test and count `request stats` warnings once the node is idle.
- A full random sandbox scenario, start to finish, is still untested.

## Cost watch

- Budget is $150 a month. AKS control plane is on the free tier. Nodes bill by the hour, so keep to one small node and let `lab-nightly-cleanup` destroy it.
- Not this week: Azure Firewall, VPN gateway, Application Gateway.
- To keep the lab up overnight, set `LAB_KEEP_UNTIL` to the next UTC date.

## Applied Skills (picked Dec 4)

- Secure Azure services and workloads with Microsoft Defender for Cloud regulatory compliance controls: best SC-500 fit, matches the NIST audit-mode policy from Week 2.
- Configure and migrate to Azure Database for PostgreSQL: before Week 10.
- Assessments are live labs in Microsoft's environment (about 2 hours, 72 hours between launches) and do not touch your Azure budget. Take them in a weekend hour or a spare Thursday.
