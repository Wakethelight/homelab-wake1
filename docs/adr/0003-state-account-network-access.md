# 0003: Network access to the Terraform state account

- Status: proposed
- Date: 2026-12-04

## Context

The state account currently has public network access enabled and is exempt from
`lab-baseline` until a date (see the exemption). GitHub-hosted runners reach it over the
public internet. Week 3 proved the private endpoint pattern on a throwaway account.

## Options

| Option | What it is | Pros | Cons |
|---|---|---|---|
| A | Extend the policy exemption | Zero work. Nothing can break. | The exemption is a debt with an expiry. Public path stays. |
| B | Private endpoint plus a self-hosted runner in the VNet | Closes the public path. Matches the work pattern. | A runner that is up at 04:23 UTC. It cannot be ephemeral: chicken-and-egg with the nightly cleanup. Costs money all month. |
| C | Keep public access but restrict by IP allowlist | Cheap. | GitHub-hosted runner IPs change. Allowlist rot. |
| D | Move state to a different backend | Out of scope. | Migration risk. |

## Decision

I think for now we will keep the current way of A. To my understanding, this is still secure as it is pulling ephemeral creds based on the token and service account. And in all reality, there has to be some kind of openness to allow for remote runners to deploy. Optiion C I think would be the MOST secure option, but not always feasible at this time. 

## Consequences

Ill accept that or now the storage account is public. I Ithink we might need to look at ways to lock it down still potentially, but I believe we already have RBAC in place for this. The next best step is doing some kind of allow only from x rule as described in C, but that would need to be something that can be either automated in case things change, or something that follows a tag similiar to how Azure NSG's can use service tags to allow azure services, without exposing the direct IP's associated. 