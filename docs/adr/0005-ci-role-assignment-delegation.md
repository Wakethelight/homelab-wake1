# 0005: Let CI manage the AKS role assignments

- Status: superseded by [0007](0007-ci-role-assignment-subscription.md) on 2026-12-23
- Date: 2026-12-10

## Context

The CI identity (GitHub OIDC) is Contributor on the subscription. Contributor cannot write or delete role assignments. lab-ephemeral creates two for the AKS identity: Network Contributor on the AKS subnet and Private DNS Zone Contributor on the private DNS zone, both inside rg-lab-core-net. Until now these were applied from my PC. The goal is that lab-core and lab-ephemeral can be applied and destroyed from GitHub Actions without a local run, including the nightly destroy, which has to delete those role assignments.

## Options

| Option | What it is | Pros | Cons |
|---|---|---|---|
| A | Give CI "Role Based Access Control Administrator" on rg-lab-core-net, with an ABAC condition limiting it to Network Contributor and Private DNS Zone Contributor | Smallest grant that works. CI cannot grant itself Owner or anything else, and cannot touch other scopes. Teaches delegated role assignment, an SC-500 and AZ-305 topic. | Condition syntax is easy to get wrong. A new role in lab-eph outside the list or outside the resource group needs the grant widened on purpose. The grant itself is applied by hand. |
| B | Give CI Owner or User Access Administrator | Nothing ever fails. | CI can grant itself anything. Already rejected in Week 2 notes. |
| C | Move the identity and role assignments into lab-core (permanent, free) and apply them once from my PC | CI never writes role assignments in lab-eph. | lab-core applies in CI on every merge, so any later change to them needs the PC again. The nightly destroy would no longer test the pattern I want to learn. |

## Decision

Option A. Scope is rg-lab-core-net, not the subscription, because both targets live there. The grant is created by scripts/grant-ci-rbac-delegation.sh, run by me once, because CI cannot give itself this role.

## Consequences

- A role assignment on any other scope or role fails in CI with AuthorizationFailed. That is intended. Widen the condition in a new ADR revision, not quietly.
- The condition covers write and delete. Without the delete half, CI could remove any role assignment in the group.
- Verify with: az role assignment list --assignee <CI object id> --all
- Review again when the CI identity is split into plan and apply identities.
