# 0006: How the triage agent proves who it is, and what it may send out

- Status: accepted
- Date: 2026-12-22

## Context

A new agent on the Pi cluster reads Kubernetes state, sends it to a model in Azure, and posts a diagnosis to Discord. The Pi cluster is outside Azure, so it has no managed identity. The model endpoint is public until the Week 7 VPN. The repo is public. Log text can hold secrets, and it can hold text written by someone else.

Two decisions follow.

## Decision 1: how the Pi proves who it is

| Option | How it works | Good | Bad |
|---|---|---|---|
| A | Foundry API key in a Kubernetes Secret | One value, works in minutes | Anyone who gets the key has free rein on my Foundry account, and the logs can't tell them from the agent |
| B | Entra app with a client secret in a Kubernetes Secret | Permissions are tied to one app. Easy to rotate, or to delete a secret that was exposed | Still a stored secret, and it has to be updated in two places. Common and well understood |
| C | Entra app with a certificate | The private key never leaves the cluster. Entra only holds the public half, and a self-signed certificate is enough | The private key is still a stored secret to protect and rotate, and the code is harder than B |
| D | Workload identity federation: Entra trusts the K3s token issuer | No stored Azure secret. Azure trusts the cluster, so a leak on the Azure side gives no control of the cluster | Anyone who controls the cluster, or can create pods in the triage namespace, can act as the agent in Azure. Entra must be able to reach the cluster's token issuer |

**My pick:** Option B

**Because:** It is the best mix for a first version. The permissions belong to one app with one role, and a leaked secret can be rotated or deleted without touching anything else.

**What I give up:** The quick setup of an API key. Compared with D, I still have a stored secret, and it works from anywhere until Week 7.

**What would change my mind:** D is the logical next step once the cluster is established and time permits. The Azure side can already be done in Terraform. The missing part is publishing the K3s issuer where Entra can reach it, and changing the API server flags on three nodes. If that becomes simple, or a second app on the Pi needs Azure, I move to D.

## Decision 2: what may leave the cluster

| Option | What is sent | Good | Bad |
|---|---|---|---|
| A | Everything the API returns, all namespaces | Very rich in data | High chance of sending sensitive data by accident |
| B | One namespace, chosen fields only, redacted, with a size cap | I decide what goes out, and I control size and cost | Tedious to set up. Data can be incomplete because of the size cap, and redaction can miss something |
| C | Status only, no logs or event text | Simple | Not enough data, so it does little more than the alerting I already have |

**My pick:** Option B

**Because:** I want to choose which logs and namespaces are sent. The real limit is exposure, not cost.

**What I give up:** Visibility into everything else that could happen in the cluster.

**What would change my mind:** A is too much without strong controls, even if the model were free. Moving from B toward A would need very good controls that limit secret and sensitive data exposure. C only makes sense for basic status reporting to a watch floor.

## Consequences

- **Detection is weak today.** If the agent's client secret were stolen, nothing would alert me. The daily digest only sees the Pi cluster, and the thief would call Azure from somewhere else. The places to look are the app's sign-in logs in Entra and the token metrics on the Foundry account. The budget alert is only a late backstop.
- **First move if it leaks:** remove the app's role on the Foundry account, then delete the leaked secret. Deleting the secret alone is not enough, because a token that was already issued stays valid until it expires.
- **Rotation, in order:** create a new secret, save it in Bitwarden, update the Kubernetes Secret, run the agent once to prove it works, then delete the old secret. No restart is needed, because each run is a new pod.
- **The secret expires 2027-03-31.** The next run after that fails and says so in Discord. I also set a calendar reminder for two weeks before.
- **The agent sees one namespace.** It cannot read Secrets, ConfigMaps or Jobs. Starting in the sandbox keeps the blast radius small and gives me test cases before I add other namespaces, like testing in dev before prod.
- **Week 7 closes the public endpoint.** After that, a stolen secret is useless without a path into my network.
