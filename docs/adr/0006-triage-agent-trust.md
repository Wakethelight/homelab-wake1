# 0006: How the triage agent proves who it is, and what it may send out

- Status: proposed
- Date: 2026-12-__

## Context

A new agent on the Pi cluster reads Kubernetes state, sends it to a model in Azure, and posts a diagnosis to Discord. The Pi cluster is outside Azure, so it has no managed identity. The model endpoint is public until the Week 7 VPN. The repo is public. Log text can hold secrets, and it can hold text written by someone else.

Two decisions follow.

## Decision 1: how the Pi proves who it is

| Option | How it works | Good | Bad |
|---|---|---|---|
| A | Foundry API key in a Kubernetes Secret | One value, works in minutes | |
| B | Entra app with a client secret in a Kubernetes Secret | | |
| C | Entra app with a certificate | | |
| D | Workload identity federation: Entra trusts the K3s token issuer | No stored Azure secret | |

(Fill in the empty cells first. That is the exercise.)

**My pick:**

**Because:**

**What I give up:**

**What would change my mind:**

## Decision 2: what may leave the cluster

| Option | What is sent | Good | Bad |
|---|---|---|---|
| A | Everything the API returns, all namespaces | | |
| B | One namespace, chosen fields only, redacted, with a size cap | | |
| C | Status only, no logs or event text | | |

**My pick:**

**Because:**

**What I give up:**

**What would change my mind:**

## Consequences

-
