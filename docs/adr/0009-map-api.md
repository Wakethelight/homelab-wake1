# 0009: Where the live map API runs

- Status: accepted
- Date: 2026-12-29

## Context

The map needs facts from three places, has no login, must not leak a sandbox answer, and must not say "everything is fine" when a source is silent.

## Options

| Option | Good | Bad |
|---|---|---|
| A. Add it to the running lab-api | Least work | A pod has one ServiceAccount, so `pulse-reader` would have to be widened, and the digest uses it too |
| B. Own Deployment, same image, own account | Same build and pattern as the ops console. Later the Azure credential (J11) stays away from the digest | One more small pod |
| C. Let the browser call Prometheus and Kuma | No backend | Every viewer needs a route to every tool, and Azure could never work this way |

## Decision

**My pick:** Option B

**Because:** This allows for control over the map api deployment and reduced blast radius of changes that might need to happen as the environment continues to grow and improve. It also follows a common repeatable pattern, which is consistent with why we use containers/code.

**What I give up:** One more pod and one more version to bump. There is also no login, so anyone on my tailnet can see it.

**What would change my mind:** If the map needs its own release schedule, I would give it its own image instead of sharing lab-api's.

## Consequences

- One more place to change on every lab-api version bump.
- Its another pod to deploy and manage, so it increases overall sprawl. But this is what happens anywhere. as things grow and evolve and new things are needed, more things are added that then need to be managed.
