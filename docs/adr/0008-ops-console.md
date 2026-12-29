# 0008: Where the ops console runs, and what it may do

- Status: proposed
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

**My pick:** Option B is the option we went with I think.

**Because:** It lends to a consistent deployment model, tokens are short lived, and it gives more practice towards network policy, which is something I need to smarten up on more.

**What I give up:** There is the risk of the fake identity header. but I find this to be a small loss. I also lose the ability to manage nodes and cluster if the cluster goes down, which would lend to using the gateway.

**What would change my mind:** have a deployment in the gateway sounds fun and cool, but a token that never expires seems to be a huge vector of weakness security wise. Option C also sounds somewhat promising, but might having no login goes against even basic security/ZT principles

## Consequences

- **The risk I accept:** permission to patch a Deployment is more than "restart". It can also change the image or mount any Secret in that namespace. I accept that for homepage, kuma and sandbox because its an initial deployment, and the hope is to be able to eventually extend this across the cluster so I can update and change things without needed to necessarily be at my main computer.
- **Left out on purpose:** `pulse`, because it just wasnt part of the initial build. Node reboots, because ssh keys could be cumbersome. for an initial buildout, iits not needed, but I might want to do this or have the capability eventually to be able to restart via a console like this. 
- **Never remove:** the NetworkPolicy `ops-api-from-tailscale-only`, because this overall improves security to prevent someone to just come in and restart/do things.
