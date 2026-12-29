# 0008: Where the ops console runs, and what it may do

- Status: accepted
- Date: 2026-12-29 (built 2026-12-23)

## Context

I want to restart a few services from a web page, know who did it, and keep the damage small if the app is hijacked.

## Options

| Option | Good | Bad |
|---|---|---|
| A. A service on pi-gw | The page still loads if the cluster is down | Needs a cluster token that never expires, stored on the gateway. A second place to deploy and patch |
| B. In the cluster, own Deployment and account, lab-api image | No stored token: Kubernetes issues a short-lived one. Same build and deploy path I already have | Other pods could fake the identity header, so it depends on a NetworkPolicy that works |
| C. Buttons in the running lab-api | Least work | Write access lands in the app that Homepage reads with no login |

## Decision

**My pick:** Option B

**Because:** It lends to a consistent deployment model, tokens are short lived, and it gives more practice towards network policy, which is something I need to smarten up on more.

**What I give up:** Any pod could fake my identity header if the NetworkPolicy were missing, so the login depends on that one policy. I tested that it works. I also lose the console when the cluster is down, which pi-gw would have kept.

**What would change my mind:** If I need to manage nodes while the cluster is down, A is worth another look, as long as its token is short-lived or very limited. C stays out, because having no login goes against basic zero trust principles.

## Consequences

- **The risk I accept:** permission to patch a Deployment is more than "restart". It can also change the image or mount any Secret in that namespace. I accept that for homepage, kuma and sandbox because its an initial deployment, and the hope is to be able to eventually extend this across the cluster so I can update and change things without needed to necessarily be at my main computer.
- **Left out on purpose:** `pulse`, because its Secrets hold my Discord webhooks and Kuma push URLs, and patch access could expose them. Node reboots, because they need an SSH key that can reboot the etcd nodes. That is not needed for an initial buildout, but I might want it eventually.
- **Never remove:** the NetworkPolicy `ops-api-from-tailscale-only`, because this overall improves security to prevent someone to just come in and restart/do things.
