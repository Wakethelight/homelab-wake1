# 0003: Network access to the Terraform state account

- Status: accepted
- Date: 2026-12-03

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

The account is public, but it only accepts short-lived Entra tokens from GitHub OIDC, with shared keys off. Closing the public path means B, which costs a runner all month, so that waits. An IP allowlist (C) doesn't fit GitHub-hosted runners: the firewall takes 400 IP rules and has no service tags.

## Consequences

Ill accept that or now the storage account is public. I think we might need to look at ways to lock it down still potentially, but I believe we already have RBAC in place for this.