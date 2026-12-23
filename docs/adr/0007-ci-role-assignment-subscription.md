# 0007: Let CI assign roles across the lab subscription

- Status: accepted (grant applied and checked 2026-12-23)
- Date: 2026-12-23
- Replaces: [0005](0005-ci-role-assignment-delegation.md)

## Context

ADR 0005 lets CI assign two roles (Network Contributor, Private DNS Zone Contributor) on one resource group (rg-lab-core-net). That covered AKS networking. Week 5 added a third, Key Vault Secrets User on the vault, and CI could not create it, so I had to apply lab-core from my PC. Most new Azure pieces bring a role assignment with them, so this will keep happening.

If CI owns the Terraform state, it should be able to apply everything in it. A half-permitted pipeline pushes me back to manual applies.

## Options

| Option | What it is | Good | Bad |
|---|---|---|---|
| A | Keep 0005 and add roles and scopes one at a time | Smallest grant | A manual step for almost every new feature |
| B | Make CI Owner | Nothing fails | CI can create another Owner. Someone who hijacks it once can keep access after I fix the pipeline |
| C | Role Based Access Control Administrator on the subscription, with a condition blocking three roles: Owner, User Access Administrator and Role Based Access Control Administrator | Every ordinary role assignment works from CI. CI cannot make itself or anyone else an admin, or remove my Owner role | CI can still give itself or others data access, such as reading Key Vault secrets |

## Decision

Option C. It removes the daily friction and keeps the one limit that matters. Nothing in this repo needs CI to assign those three roles.

The grant is made by scripts/grant-ci-rbac-delegation.sh, run by me, because CI must not be able to change its own limits.

## Consequences

- Role assignments belong in Terraform next to the resource that needs them. No more PC applies for them.
- **What I accept:** a hijacked CI run could grant itself access to any data in the subscription. It is a lab subscription with a budget and no real data.
- **The weak spot is pull requests.** The same identity is trusted for pull_request and for main, so code in a PR runs with these rights before anything is merged. GitHub does not give PRs from forks a token for this, so the exposure is my own branches and the third-party actions in the workflows. Splitting plan from apply (OVERFLOW F3) fixes it and matters more after this change.
- A plan does not check permissions. An assignment CI may not make still plans cleanly and then fails on apply with AuthorizationFailed.
- **At work:** the same pattern, but scoped to the landing zone and with an explicit list of allowed roles and principal types.

## Verify

`az role assignment list --assignee <CI object id> --all` shows Role Based Access Control Administrator once, on the subscription, with a condition, and no longer on rg-lab-core-net.
