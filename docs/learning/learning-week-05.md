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
| | | | | | |
| | | | | | |

## Commands I looked up twice
- 

## Kubernetes this week
- 

## Azure study notes (AZ-700 / SC-500)
- 

## Questions I still have
- 

## Next week
- 
