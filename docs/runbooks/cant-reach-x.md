# Runbook: "I can't reach X" - the checks I run, in order

**Use when:** something (a VM, a pod, a pipeline) cannot reach something else (a storage account, an API, another VM).
**Rule:** go top to bottom and **stop at the first check that fails**. Do not skip ahead to NSGs because they are the usual suspect. Name resolution fails more often than the firewall does, and it fails in a way that looks like a firewall problem.

Started in Week 3 of the lab. The "I saw" columns are yours to fill from your own break/fix runs; keep the commands in sync with what actually worked.

## Step 0: Say the problem precisely (1 minute)

Write down: **from** what, **to** what (name, IP, port), the **exact error text**, and **what changed** in the last day.

The error text already narrows it down:

| What you see | Usually means | Start at check |
|---|---|---|
| `Could not resolve host`, `NXDOMAIN`, `bad address` | The name does not resolve at all | 2 |
| It resolves, but to a **public** IP when you expected a private one | The private DNS zone is not linked, or the name is not covered by it | 2 |
| Immediate `connection refused` | You reached a host that is not listening (K8s: Service has no endpoints) | 5 |
| Hangs, then `timed out` | Traffic is being dropped: route, NSG, firewall, rejected private endpoint, a black-hole route | 3, 4, 5 |
| HTTP `403` with an Azure error body | You reached the service. Now it is auth, a service firewall, or "public access disabled" | 6 |
| `RequestDisallowedByPolicy` | Azure Policy denied a create or update | 7 |

## Check 1: Is the source alive?

```powershell
az vm get-instance-view --resource-group rg-lab-eph-compute --name vm-spoke1-test --query "instanceView.statuses[1].displayStatus" -o tsv
```

**Good:** `VM running`. **Bad:** `VM deallocated`: the lab VM auto-shuts down at 21:00 Eastern. `az vm start ...` and retry.
I saw:

## Check 2: What does the name resolve to, from where the traffic starts?

Run the lookup **on the source**, not on your PC. Your PC and the VM get different answers on purpose (split-horizon DNS).

```powershell
$acct = az storage account list --resource-group rg-lab-eph-privatelink --query "[0].name" -o tsv
$r = az vm run-command invoke --resource-group rg-lab-eph-compute --name vm-spoke1-test --command-id RunShellScript --scripts "@scripts/vm/dns-check.sh" --parameters $acct -o json | ConvertFrom-Json
$r.value[0].message
```

**Good:** the name resolves to an address inside `10.61.2.0/24` (the private endpoint subnet).
**Bad, public IP:** the VNet is not linked to the private zone. Check the links:

```powershell
az network private-dns link vnet list --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net -o table
```

**Bad, NXDOMAIN or no answer:** the zone is linked but has no record for this account:

```powershell
az network private-dns record-set a list --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net -o table
```

Also check the VNet is not pointing at a custom DNS server that does not know the zone:

```powershell
az network vnet show --resource-group rg-lab-core-net --name vnet-spoke1 --query "dhcpOptions" -o json
```

I saw (unlinked zone):
I saw (record deleted):

## Check 3: Is there a route to that address?

```powershell
az network nic show-effective-route-table --resource-group rg-lab-eph-compute --name nic-vm-spoke1-test -o table
```

**Good:** the destination prefix matches a route with next hop `VnetLocal` (or the next hop you intend). **Remember:** the longest prefix wins, so the VNet's own range beats `0.0.0.0/0`. In this lab `0.0.0.0/0` goes to a virtual appliance that does not exist, so **anything leaving the VNet (including a public storage IP) is silently dropped**.
I saw:

## Check 4: Does an NSG or firewall drop it?

```powershell
az network nic list-effective-nsg --resource-group rg-lab-eph-compute --name nic-vm-spoke1-test -o json
```

Read the rules for the direction and port you care about. Private endpoint traffic is **not** filtered by NSGs while the subnet's `private_endpoint_network_policies` is `Disabled` (the lab default).
I saw:

## Check 5: Is the destination there, and does it accept me?

For a private endpoint, the connection must be **Approved**:

```powershell
$sa  = az storage account show --resource-group rg-lab-eph-privatelink --name $acct --query id -o tsv
az network private-endpoint-connection list --id $sa --query "[].{name:name, status:properties.privateLinkServiceConnectionState.status}" -o table
```

**Bad:** `Rejected` or `Disconnected`. DNS and routing are fine, but nothing answers. Approve it again:
`az network private-endpoint-connection approve --id <connection id> --description "approved"`.
I saw:

## Check 6: Auth and service-side firewall

You get an HTTP status, so the network is fine. Read the error **code**:

- `AuthenticationFailed` / `AuthorizationPermissionMismatch`: credentials or RBAC. Data-plane access needs a data role such as *Storage Blob Data Reader*, not just Reader.
- `AuthorizationFailure` ("not authorized to perform this operation"): the service firewall or "public network access: Disabled" rejected the **source IP**. You came in over the public path. Go back to Check 2: you should be on the private path.
- `KeyBasedAuthenticationNotPermitted`: shared keys are turned off on the account.

I saw:

## Check 7: Did Azure Policy deny it?

A deny happens at **create or update** time, with `RequestDisallowedByPolicy`. The message names the assignment and shows the non-compliance message we wrote. See `az policy assignment list` and the compliance steps in `docs/week-02.md`.

## Check 8: What changed?

```powershell
az monitor activity-log list --offset 2h --query "[].{time:eventTimestamp, op:operationName.localizedValue, who:caller, status:status.value}" -o table
```

Deleted links, deleted records, rejected connections and policy changes all show up here. Fill this in last, but remember it exists: it is the fastest check when something that worked yesterday is broken today.

## Week 3 break/fix log

| Break | What I did | Check that found it | What DNS said | What TCP/HTTPS did | Fix |
|---|---|---|---|---|---|
| 1. Unlink the zone | `az network private-dns link vnet delete ... link-spoke1` | name resolution? | DNS still showed the correct name, but the IP was public |  it timed out/failed with HTTP code 000| redeploy terraform to fix the link to spoke1|
| 2. Delete the A record | `az network private-dns record-set a delete ...` | doing a dns check, the server couldnt fine the SA. NXDomain | server can't find saephwakelabpl1.blob.core.windows.net: NXDOMAIN | 443 faiiled and HTTP code 000 | need to re-add the A record to dns |
| 3. Reject the endpoint connection | `az network private-endpoint-connection reject ...` | connection is being rejected | | | az network private-endpoint-connection approve --id $pec --description "fixed" |

## The same order inside Kubernetes

| Layer | Azure | Cluster |
|---|---|---|
| Name | private DNS zone, VNet link, record | CoreDNS: `k exec <pod> -- nslookup <svc>` |
| Is anything behind the name? | private endpoint connection `Approved` | `k get ep <svc>` is not `<none>` |
| Path | route table, NSG | NetworkPolicy (and did it allow DNS?) |
| Auth | RBAC, keys | RBAC, ServiceAccount |
