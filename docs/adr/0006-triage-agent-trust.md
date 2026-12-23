# 0006: How the triage agent proves who it is, and what it may send out

- Status: proposed
- Date: 2026-12-22

## Context

A new agent on the Pi cluster reads Kubernetes state, sends it to a model in Azure, and posts a diagnosis to Discord. The Pi cluster is outside Azure, so it has no managed identity. The model endpoint is public until the Week 7 VPN. The repo is public. Log text can hold secrets, and it can hold text written by someone else.

Two decisions follow.

## Decision 1: how the Pi proves who it is

| Option | How it works | Good | Bad |
|---|---|---|---|
| A | Foundry API key in a Kubernetes Secret | One value, works in minutes | If someone gets this API key, they can have free reign on my foundry |
| B | Entra app with a client secret in a Kubernetes Secret | permissions can be tied to a app, easier to rotate secrets or delete bad secrets in case of exposer | needing to update a secret in 2 places can become cumbersome, but it is a practice we use in our work environment for things like virtru/keycloak. |
| C | Entra app with a certificate | certificates create trusts, and do better at identity verification when tied to an environment | very techinical to deploy, especially in a PQC era of IT we are going. Also needed global trust is hard, especially in a small lab environment |
| D | Workload identity federation: Entra trusts the K3s token issuer | No stored Azure secret | The reverse of the first option occurs, where if that key gets out in the wrong hands, it becomes that much easier to add and take control of the cluster|

(Fill in the empty cells first. That is the exercise.)

**My pick:**
Option B 
**Because:**
The best mix, as thata is what we use for work for multiple apps that also tie into containers. Also alows for easy rotation in case of a misshap
**What I give up:**
Ease of deployment via the foundry api key
**What would change my mind:**
Complexity of deployment, especially in the communication and validation between the pi and azure.

## Decision 2: what may leave the cluster

| Option | What is sent | Good | Bad |
|---|---|---|---|
| A | Everything the API returns, all namespaces | very rich in data | high possiblity of inadvertant data being broadcasted. |
| B | One namespace, chosen fields only, redacted, with a size cap | able to articulate what goes, ganularity, control of data size and sets to control costs | tedious to setup, and higher potential for errors or incomplete data due to size cap |
| C | Status only, no logs or event text | simple | not data rich so this would do little more than the alerting I already have in place |

**My pick:**
B
**Because:**
Practice for ganularity of what logs and namespaces to send for.
**What I give up:**
getting visibility for everything that could happen in the cluster
**What would change my mind:**
If costs were not as impacted becasue this is a lab environment.
## Consequences

-
