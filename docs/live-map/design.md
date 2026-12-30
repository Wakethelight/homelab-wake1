# Live map: design note

One page that shows the whole lab: the Pi cluster, Azure core, Azure ephemeral and the outside services. It updates itself when something is deployed or destroyed. The build steps are J8 to J12, J14 and J15 in [OVERFLOW.md](../../OVERFLOW.md). Nothing in the roadmap waits on this.

- Status: parts 1 to 3 (J8 to J10) live since 2026-12-29, version 2 (J14) since 2026-12-30. Progress is in [README.md](README.md)
- Date: 2026-12-23

## What it is, and what it is not

- It is read-only. The action buttons are a separate app, the ops console ([docs/ops/](../ops/README.md), J1), with its own permissions.
- It is not a monitor. Kuma, Prometheus and Healthchecks still decide what is wrong. The map only displays it and never sends an alert.
- It never shows the cause of a sandbox fault, only the symptom.

## How it fits together

```
Kubernetes API ----+
Prometheus --------+--> lab-api /api/v1/overview --> map page --> phone or PC over Tailscale
Kuma --------------+         ^
Azure Resource Graph --------+
k8s/map/map.yaml (planned items, outside services, lines)
```

The browser talks only to lab-api. It never holds a token and never calls Prometheus or Azure itself.

## Where each thing goes

| Area | Rule | Look |
|---|---|---|
| Home lab | Nodes, chosen Deployments and CronJobs, plus pi-gw. Each node is a platform with its own apps on it | Steel |
| Azure core | tag `lifecycle = permanent` | Teal |
| Azure ephemeral | tag `lifecycle = ephemeral` | Pale blue |
| Unsorted | No valid tag | Grey. Something here means a tagging mistake |
| Outside services | Listed in `map.yaml` | Sand |

Position is automatic: each platform is a grid that keeps its size, so the blocks shrink when there are more of them. An app without a known node goes on a tile called "Not on a node". Sort by a fixed key (type, then name) so blocks do not jump around between refreshes.

## Block states

| State | Meaning | Look |
|---|---|---|
| up | Found and healthy | Solid color |
| warn / down | A source reports a problem | Yellow / red |
| maintenance | A cordoned node, or a Kuma maintenance window. Not a problem | Cyan edge |
| off | Switched off on purpose (scaled to 0, suspended). From J11 also: built, but not found in Azure | Outline, "off" |
| not connected yet | A built Azure item, until J11 asks Azure | Outline in the area color |
| not checked | In `map.yaml`, and no source checks it | Solid, "not checked" |
| planned | In `map.yaml` with `built: false` | Outline, "Week N" |
| unknown | The source did not answer | Last known state, faded, with its age |

- From J11, `off` and `planned` are told apart by one flag, so lab-api needs no database. Flip `built` to `true` in the same pull request that adds the Terraform.
- `unknown` matters. If Azure sign-in fails, the page must not claim that everything was destroyed.

## `map.yaml`

Everything the map cannot discover. It holds names only, no secrets, because the repo is public.

```yaml
items:
  - { id: aks, name: AKS, area: ephemeral, shape: cubes }
  - { id: vpn, name: VPN gateway, area: ephemeral, shape: router, built: false, week: 7 }
  - { id: discord, name: Discord, area: outside, shape: tile }

lines:
  - { from: deployment/kuma/uptime-kuma, to: discord, label: alerts }
  - { from: pi-gw, to: vpn, label: VPN }
```

The real file is `k8s/map/map.yaml`, and its comments explain every key. Three things changed from the first idea when part 3 was built:

- It is mounted as a ConfigMap, so an edit needs a merge and `k8s/map/apply.sh`, not a new lab-api version.
- A line has no `planned` flag. It is dashed while one of its ends is planned.
- J11 adds the key that matches an item to a real Azure resource.

## Permissions

### Kubernetes

- Create a new ServiceAccount, `map-reader`. Do not widen `pulse-reader`, because the daily digest uses it too.
- Grant list on nodes, deployments and cronjobs.
- Do **not** grant Pods, Jobs or ConfigMaps. A pod status such as `ImagePullBackOff` would be a spoiler too. The sandbox answers live there. A CronJob's own status already has `lastScheduleTime` and `lastSuccessfulTime`, which is enough.
- Which app runs on which node comes from Prometheus (kube-state-metrics), so version 2 needed no new rights. The queries leave the sandbox out, and `overview_core.py` hides it a second time.

### Azure

- **Use a separate Entra app from the triage agent.** One app per job, so either can be revoked alone.
- **Scope: Reader on the lab subscription.** Reader on each resource group sounds tighter, but the ephemeral groups are deleted every night and their role assignments go with them. Put the assignment in `lab-core` Terraform. CI can create it (ADR 0007).
- **Sign-in:** ADR 0006 says a second Pi app that needs Azure is the trigger to move from a client secret to federation. This is that second app. Do I4 first, or write down why not.
- What a stolen credential could do: read the configuration of every resource in the subscription. It cannot change anything or read Key Vault secret values.

## The Azure query

Paste this into Resource Graph Explorer in the portal to see today's result before writing any code. On 2026-12-29 a count by type and `lifecycle` tag showed only permanent items, plus two kinds without a tag: one storage account and five Network Watchers. This query leaves the watchers out.

```kusto
resources
| where type in~ (
    'microsoft.network/virtualnetworks',
    'microsoft.network/privatednszones',
    'microsoft.network/privateendpoints',
    'microsoft.network/applicationgateways',
    'microsoft.network/virtualnetworkgateways',
    'microsoft.network/dnsresolvers',
    'microsoft.keyvault/vaults',
    'microsoft.cognitiveservices/accounts',
    'microsoft.containerservice/managedclusters',
    'microsoft.compute/virtualmachines',
    'microsoft.storage/storageaccounts',
    'microsoft.apimanagement/service')
| where resourceGroup !startswith 'mc_'
| extend lifecycle = tostring(tags['lifecycle'])
| project id, name, type, resourceGroup, lifecycle
| order by type asc, name asc
```

- The `tags` module puts `lifecycle` on the resources as well as the groups, so no join is needed.
- The type list keeps out NICs, disks and NSGs. The `mc_` line keeps out the group AKS creates for its own nodes.
- Predict: with ephemeral destroyed you see only the permanent items. After an apply, the VMs, AKS and private endpoints join them.
- Predict: the Terraform state account may show up as unsorted if it has no `lifecycle` tag. That would be the map doing its job.
- Show the VNets as one block and the private DNS zones as one block, or core fills up with near-duplicates.

## Refresh

- lab-api polls Azure every 60 seconds in the background and serves the cached answer. Page views never trigger an Azure call.
- Resource Graph is eventually consistent, so expect a short delay after an apply or destroy.
- Microsoft's example limit is 15 queries per 5 seconds per user, and it can change. One query a minute is far below it.

## Colors

Two schemes, picked with the Colors button. Forged steel is the default, Cold iron is the second. Version 2 replaced the first scheme, Midnight. All values are at the top of `lab-api/app/map_page/map_page.css`, and the rest of the CSS only uses their names.

| Use | Forged steel | Cold iron |
|---|---|---|
| Background / panel | `#101214` / `#1b1e22` | `#0a0f14` / `#131b23` |
| Text / muted text | `#e8eaec` / `#a9b0b7` | `#e6edf3` / `#a0b0bf` |
| Accent | `#ff7a2e` | `#4cc9f0` |
| Home | `#d3d9de` | `#bcd0e2` |
| Azure core | `#4fc3d9` | `#5fe0c8` |
| Azure ephemeral | `#8fb8f2` | `#99bdff` |
| Outside | `#d8c9a8` | `#dfe3e8` |
| Down / warning / maintenance | `#ff8f7a` / `#ffd76a` / `#74e0f2` | the same |

Draw the blocks as SVG. Each one is three flat faces, so no 3D library is needed.

## Decisions to make before building

1. Federation (I4) or a second client secret for the Azure sign-in.
2. Decided 2026-12-27: a separate Deployment, `map-api` (ADR 0009). It keeps the Azure credential away from the digest and the Homepage card.
3. Whether pi-gw gets its own node-exporter. It is not in the cluster, so Prometheus has no temperature for it today.

## Commit

```powershell
git add docs/live-map/design.md
git add OVERFLOW.md
git commit -m "Add live map design note and overflow items J8 to J12"
git push
```
