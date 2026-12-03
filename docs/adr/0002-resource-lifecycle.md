# ADR 0002: Resource lifecycle (ephemeral vs permanent)

- **Status:** accepted (thresholds revised 2026-12-03 for a $150 budget: about $15/month per resource, about $30/month total)
- **Date:** 2026-11-23
- **Updated:** 2026-11-30 (Week 3: private endpoint and private DNS zone classified; cleanup built; open questions answered). 2026-12-03 (budget raised from $50 to $150; thresholds scaled to match).

## Context

The lab has a $150 monthly budget (raised from $50 on 2026-12-03) and runs things that bill by the hour (VMs, later AKS and an NVA) next to things that cost nothing while idle (VNets, NSGs, route tables). Until now `envs/lab` was all or nothing: either everything was applied or everything was destroyed, and forgetting to destroy meant paying for idle compute.

## Decision

1. **Every resource group carries a `lifecycle` tag** whose value is `ephemeral` or `permanent`. Azure Policy denies resource groups without it, and the `tags` and `resource-group` Terraform modules reject bad values at plan time.
2. **Lifecycle is decided per resource group.** A group is all one or the other, so cleanup can act on whole groups.
3. **Terraform layout:**
   - `envs/guardrails`: policy and budget. Always applied on merge.
   - `envs/lab-core`: `permanent` resources. Applied on merge, never auto-destroyed.
   - `envs/lab-ephemeral`: `ephemeral` resources. Applied by hand, destroyed on a schedule.
4. **Classification rule (scaled 3x on 2026-12-03 with the budget):**
   - If it costs nothing while idle, it is `permanent`.
   - If it has an idle cost, it is `permanent` only when that cost is **at most about $15 a month**, **and** the total of all permanent idle costs stays **at most about $30 a month** (20% of the budget).
   - Anything else is `ephemeral`.
   - Anything that something else always needs (the state storage account) is `permanent` regardless.
5. **Cleanup:** `lab-nightly-cleanup.yml` destroys `envs/lab-ephemeral` every night, then a backstop job deletes any resource group tagged `lifecycle=ephemeral` (and not `sweep=skip`) that Terraform doesn't know about (test groups created with the CLI). The repo variable `LAB_KEEP_UNTIL` (UTC date) pauses both.

## Classification table

Fill the last column from the Azure pricing calculator for your region. I haven't put prices here on purpose: they change, and checking them is part of the exercise.

| Resource | Idle cost? | Class | Your estimate ($/month) |
|---|---|---|---|
| Resource groups, VNets, subnets, NSGs, route tables | None | permanent | 0 |
| VNet peering | No hourly charge; data transfer is billed | permanent | |
| Terraform state storage account | Small | permanent (needed by CI) | |
| Log Analytics workspace | Billed on data ingested | permanent while volume is tiny | |
| Private DNS zone and its VNet links | Small monthly fee per zone, plus queries | permanent (added Week 3) | |
| Test VM | Compute + disk | ephemeral | |
| NVA as a small Linux VM | Compute + disk (+ public IP if any) | ephemeral by default; see open questions | |
| Private endpoint | Hourly charge. May now fit under the $15 cap alone; check the calculator | ephemeral (decided Week 3, unchanged: it has no use without its storage account) | |
| Storage account that only exists to sit behind a private endpoint | Near zero when empty | ephemeral (it is useless without its endpoint, and lives in the same group) | |
| Azure Firewall, Bastion, APIM, AKS | Large | ephemeral, always | |

## Consequences

- Cost control no longer depends on remembering. The worst case is paying for ephemeral resources until the next scheduled destroy.
- The network can stay up between sessions, so ephemeral things attach to it quickly.
- Two lab states instead of one. `lab-ephemeral` finds `lab-core`'s subnets by name, so renaming a core subnet breaks the ephemeral plan (loudly, which is intended).
- Azure creates some groups by itself (`NetworkWatcherRG`, `MC_*` AKS node groups, Cloud Shell storage). The tag policy has to be satisfied for them or exempted. Check each when it first appears.
- A budget alerts but does not stop spending, and cost data can lag by up to a day. The nightly destroy is the real brake; the higher budget buys longer sessions, not always-on expensive services.

## Open questions

- What kind of NVA will we use? A small VM is ephemeral by default. If the idle cost (stopped VM, disk, fixed IP) lands under the threshold, it could be permanent but powered off.

## Answered

- Thresholds: $5 per resource and $10 total were accepted at the $50 budget. Scaled to $15 and $30 on 2026-12-03 when the budget became $150.
- Scheduled destroy: nightly, with a `LAB_KEEP_UNTIL` pause. Built in Week 2.