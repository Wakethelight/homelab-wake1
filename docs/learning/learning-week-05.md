# Week 5 (Dec 22 2026): secure platform + triage agent v0

## Shipped
- private Key Vault (my own module), Foundry model deployment, AKS policy baseline, and an NSG that finally applies to private endpoints.

## Build day: what I built
- 

## Broke (and how I found it)
- the plan called for D4as_v5, but that family's quota was 0 in East US. I moved to D4as_v6

## Learned
- quota and SKU availability are separate checks. `NotAvailableForSubscription` with `type: Zone` blocks only the listed zones, while `type: Location` blocks the region.
- `Reader` on a Key Vault sees the vault's settings, not its secrets. Reading a secret needs a data-plane role such as `Key Vault Secrets User`.
- `terraform plan` checks that a role assignment is valid, not that it is the right role.

## My diagnosis vs the agent's

| Fault | My answer | Minutes | Agent's answer | Agent right? | Tokens in / out |
|---|---|---|---|---|---|
| healthy baseline | | | | | |
| Service `web` had the wrong selector (`web-v2`) | Selector should be `web`. Changed it back | 20 | Same as mine | Yes | 2947/162 |
| `web` Deployment pointed at the wrong ConfigMap (`web-config-v2`) | New pod was asking for a ConfigMap that does not exist. Edited the Deployment back to `web-config` | 11 | Same as mine | Yes | 3679/239 |

## Commands I looked up twice
- 

## Kubernetes this week
- Sandbox round 1, wrong Service selector: a Service finds its pods by label only. The selector said `app: web-v2`, the pods are labeled `app: web`, so the Service had no pods behind it. Nothing reports an error, because the pods themselves are fine. Compare the selector with the pod labels.
- Sandbox round 2, wrong ConfigMap: this one took longer. The new pod could not start because it mounts a ConfigMap by name, and that name did not exist. The clue is on the pod, but the fix is in the Deployment, because the Deployment is the template the pods are built from.
- Both faults were a name in one object that did not match another object. Check what refers to what: Service to pod labels, Deployment to ConfigMap.

## Azure study notes (AZ-700 / SC-500)
- 

## Questions I still have
- 

## Next week
- 
