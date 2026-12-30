# Ops console

The page that is allowed to change things: `https://ops.tail1e129f.ts.net`. The live map only shows things, and links here.

## Files

| Part | Item | Status | Guide |
|---|---|---|---|
| 1. Three nodes, three restart buttons | J1 | Live since 2026-12-23 (lab-api 0.1.5) | [build-1-ops-console.md](build-1-ops-console.md) |
| 2. Logs, cordon, jobs, narrower rights | J16 | Guide ready. Live map version 2 is live, so it can start | [build-2-more-actions.md](build-2-more-actions.md) |

Kept elsewhere on purpose:

- Code: `lab-api/app/ops.py`. Manifests: `k8s/ops/`.
- Decisions: [ADR 0008](../adr/0008-ops-console.md), and 0012 once part 2 is built.
- Runbooks: [docs/runbooks/](../runbooks/), and [tailscale-operator-runbook.md](../tailscale-operator-runbook.md) for the operator that carries the sign-in.

## Rules

- **Never remove** the NetworkPolicy `ops-api-from-tailscale-only`. The sign-in depends on it.
- **Never add `pulse`.** Its Secrets hold the Discord webhooks.
- No reboots and no drain from the page.
- The sandbox never shows why something is broken.
