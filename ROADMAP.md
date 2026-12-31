# Roadmap: Nov 2026 to Feb 2027

> Revised 2026-12-27: one DevSecOps piece and one "you write this" block per build day, from Week 6 on. See [Learning by writing](#learning-by-writing-and-devsecops).
>
> Revised 2026-12-22: Azure work is combined so each hourly resource is built once, AI moved forward, and all optional work moved to [OVERFLOW.md](OVERFLOW.md). Main plan now ends Week 10.

Two tracks, one capstone. The Pi cluster is the free Kubernetes gym; Azure is where networking, policy, AKS, databases and AI live. Everything is built from code in this repo. A standing theme from Week 4 on: wire the Pi lab and Azure together wherever it makes sense (deploy to both, link the networks, send data across).

## Daily rhythm (1 hour weekdays, up to 1.5 on Thursday)

| Day | Focus |
|---|---|
| Mon | **Kubernetes and ingress on the Pi cluster**, in bash on `pi-node2`. 30 to 60 minutes, every week. |
| Tue | **Azure build, part 1:** the week's design decision and the Terraform, with up to 30 minutes of AZ-700 study |
| Wed | **Azure build, part 2:** identity and security on the same resources (SC-500 track, no exam date) |
| Thu | **Build day:** something new that makes the lab more useful or ties the Pi lab to Azure. Python, Terraform, Helm and pipelines get practiced here. Up to 1.5 hours. |
| Fri | **Study and log:** heavier AZ-700 study, two recall questions from earlier in the week, then merge the weekly bookkeeping PR |

- **Minimum viable day: 15 minutes.** A short day still counts. A skipped day doesn't reset anything.
- Two missed weeks in a row means cut scope, not quit.
- Weekends are off. One optional catch-up hour.
- **Spill rule:** if a build runs long, the rest goes to the weekend hour. It never takes Friday's AZ-700 study time.
- The GitHub workflow opens a "Week of ..." issue every Monday and notifies you.
- Every `docs/week-NN.md` includes a Monday Kubernetes session and one Azure build that runs across Tuesday to Thursday. Week docs hold core work only.
- **Optional work lives in [OVERFLOW.md](OVERFLOW.md)**, a separate tick-off list. Nothing in this roadmap waits on it.
- **Design first:** each build doc opens with the problem, the constraints and 2 or 3 options. I write my pick as a short ADR before reading the build steps.

## Learning by writing, and DevSecOps

Decided 2026-12-27. Copying and skimming was not building skill, so each build day in a week doc has one part I write myself. It comes with requirements, a docs link and a check, and the answer is at the bottom of the doc. The rest stays ready to paste. I try for 15 to 20 minutes, then ask for a hint, not the answer.

DevOps here means one loop: plan, code, test, release, deploy, monitor, learn. DevSecOps puts the security checks inside that loop.

| Wk | DevSecOps piece I write | Skill | Was |
|---|---|---|---|
| 6 | TFLint and Checkov in `terraform.yml`: warn, freeze a baseline, then block | YAML, Terraform | H1 |
| 7 | Pre-commit hooks with a secret scan, plus Dependabot. Small, because this is the longest week | Git, PowerShell | H3, H2 |
| 8 | Trivy scan and SBOM for the lab-api image, plus a Python test for a bug I plant | Python | F8 |
| 9 | Separate CI identities for plan and apply | Terraform, Entra | F3 |
| 10 | Flux on `k8s/sandbox/`: change something by hand and watch it get put back. Moves to the buffer if the week is full | GitOps | I2 |

## How plans and logs work

- **Plan:** `docs/week-NN.md`. Claude writes and replaces these.
- **Log:** `docs/learning/learning-week-NN.md`. At the end of a day I answer three questions from memory, and Claude saves my answers in my words. Claude fills in "Shipped" and never rewrites what I wrote.
- **Bookkeeping:** Claude keeps this file, `CLAUDE-CONTEXT.md`, `LEARNING.md` and the `OVERFLOW.md` ticks current in one PR a week. I merge it.
- **`LEARNING.md`:** only what spans weeks: the index, the benchmarks, the commands cheat sheet, and the "at work I would check first" list.

## Certification direction (decided 2026-12-03)

- **CKA: not pursuing.** Kubernetes stays a learning focus, with short timed drills for fluency but no exam, no killer.sh, no kubeadm upgrade drills. Etcd snapshot and restore stays, because this cluster has an etcd history.
- **AZ-700 (Azure Network Engineer Associate) is the exam to book.** Book it when a free Microsoft practice assessment comes back comfortably above passing. First check done early, on 2026-12-23: 61% (app delivery 40%, connectivity 42%, network security 91%). Second check in Week 9. Target sit window: Jan 25 to Feb 21, flexible.
- **SC-500 (Cloud and AI Security Engineer Associate) is a loose, when-ready goal.** No date. Wednesdays build toward it. It overlaps AZ-700 in network security and Private Link.
- **Applied Skills:** free and worth doing alongside. Done: Configure secure access to your workloads using Azure networking (last year); Secure storage for Azure Files and Azure Blob Storage (2026-12-08). Next picks are K6 and K7 in [OVERFLOW.md](OVERFLOW.md).
- **Not targets:** AZ-500 is retired (SC-500 replaces it). AZ-400 and the DevOps Engineer Expert certification retire on 2027-02-01. AZ-204 became AI-200.
- **Keep renewing** AZ-104 and AZ-305: associate and expert certifications renew free every year with an online assessment.
- **Databases** are a stated growth area: the Week 8 Postgres build, then G6 to G8 and K7 in [OVERFLOW.md](OVERFLOW.md).

## How the Azure side is laid out (since Week 2)

- `terraform/envs/guardrails`: policy and budget. Applied on merge, never destroyed.
- `terraform/envs/lab-core`: **permanent** network (hub, spoke, private DNS zones). Applied on merge.
- `terraform/envs/lab-ephemeral`: **ephemeral** things that bill by the hour (test VM, private endpoints, AKS, gateways). Applied by hand with the `terraform-lab-dispatch` workflow and destroyed every night by `lab-nightly-cleanup`.
- Every resource group carries `lifecycle = ephemeral | permanent`, enforced by Azure Policy. Classification rule and numbers are in [ADR 0002](docs/adr/0002-resource-lifecycle.md): permanent only if idle cost is about $15 per resource or less and about $30 in total (scaled 3x with the $150 monthly budget).
- Pause the nightly destroy with the repo variable `LAB_KEEP_UNTIL` (UTC date). The job runs at 04:23 UTC, which is the previous evening in US Eastern, so to keep the lab through the night of local date D, set it to D+1.

## Cost watch

- Hourly billers in the main plan: AKS nodes, Application Gateway (Week 6), VPN gateway and DNS Private Resolver (Week 7), API Management (Week 8). All of them go in `lab-ephemeral` and get priced before the build. VPN gateways take a long time to provision, so plan the apply, not the clock.
- Azure Monitor managed Prometheus bills by samples ingested plus query samples processed; retention (18 months) is included. Samples per month are about active series x (43,200 / scrape interval in minutes). Filter series before sending anything.
- Azure Managed Grafana bills per hour (Standard tier) plus per active user, with a 30-day free period for the first instance. Confirm both in the Azure pricing calculator. The Microsoft price tables did not render when I checked, so no dollar figures here are verified.

## Calendar

| Wk | Dates | One Azure build (Tue to Thu) | What it adds to the lab | Milestone |
|---|---|---|---|---|
| 0-4 | Nov 13 to Dec 10 | Foundation, policy, Private Link, hub NVA, private AKS | Pi cluster, Homepage, alerts, Lab API, Prometheus + Grafana | done |
| 5 | Dec 22 to Dec 23 *(finished early)* | **Secure platform:** AKS + Azure Policy + Key Vault with workload identity + network security, in one cluster session | Triage agent v0: reads the Pi cluster, asks a model in Azure, posts to Discord | done, AZ-700 practice #1: 61% |
| 6 | Jan 4 to 8 *(can start early)* | **Front door:** Application Gateway + WAF in front of the AKS app. Compare Load Balancer, Front Door and Traffic Manager on paper | Agent triggered by alerts and scored on all 8 sandbox faults | App delivery questions, the weakest section |
| 7 | Jan 11 to 15 | **Hybrid:** VPN gateway + DNS Private Resolver + Foundry private endpoint, in one apply | Agent reaches its model over the VPN, with public access off | |
| 8 | Jan 18 to 22 | **AI platform:** API Management as AI gateway + Foundry guardrails. AZ-700 gaps on paper: ExpressRoute, Virtual WAN, Virtual Network Manager | Postgres on the Pi, storing agent results | |
| 9 | Jan 25 to 29 | **No new build:** AZ-700 review, fix every miss | HolmesGPT vs my agent, written as a build-or-buy ADR | AZ-700 practice #2. **Book it** if the score allows |
| 10 | Feb 1 to 5 | **Capstone:** reference architecture for the whole lab. Decide the state-account exemption (expires 2027-03-01) | Backups to Azure Blob, with one real restore | Main plan done |
| Buffer | Feb 8 to 21 | AZ-700 exam window (opened Jan 25), then pick the next credential | [OVERFLOW.md](OVERFLOW.md) | |

Edit freely. The week docs are the source of truth. If a week slips, the buffer absorbs it.

### Why these are combined

- **Week 5:** Policy, Key Vault and network rules all need the same running cluster.
- **Week 7:** the resolver has nothing to resolve for until the tunnel exists, and the private endpoint is the proof that both work. The gateway bills by the hour and is slow to create, so it gets built once.
- **Week 8:** guardrails and token limits both sit in front of the same model.

## Monday Kubernetes and ingress plan

One session per week, so the commands stay in your hands. Ingress practice uses the F5 NGINX Ingress Controller (open source, `nginx.org`), plain Ingress resources, and one controller per group scoped by namespace label. The IngressClass must exist before the controller starts.

| Wk | Monday session (30-60 min) | Pairs with |
|---|---|---|
| 4 | F5 NGINX controller beside Traefik | done |
| 5 | Second controller, second class, second namespace label. Prove each ignores the other. Break it: omit `ingressClassName`; two controllers claiming one class. Then a read-only ServiceAccount, tested with `auth can-i` | The agent's identity |
| 6 | Helm as a consumer: values, upgrade, break, rollback, `helm template` | Agent v1 |
| 7 | Helm as an author: one small chart for the agent | Hybrid |
| 8 | NetworkPolicy: default deny around the agent, then allow only what it needs | AI platform |
| 9 | Timed troubleshooting from memory: Pending, ImagePullBackOff, CrashLoopBackOff, 502/503 | AZ-700 review |
| 10 | etcd snapshot and restore drill | Backups |
| After | 30-minute maintenance: one scenario and one drill from memory each Monday | keeps fluency |

## Week details

### Weeks 0-3 (done)
- W0: Pi lab. Runbook: [docs/pi-lab.md](docs/pi-lab.md).
- W1: Azure foundation. Checklist: [docs/week-01.md](docs/week-01.md). Remote state, budget, GitHub OIDC with no stored secrets, Terraform CI, hub-spoke with NSG and UDR.
- W2: Azure Policy as code. [docs/week-02.md](docs/week-02.md) and [docs/week-02-lifecycle-modules.md](docs/week-02-lifecycle-modules.md). Allowed locations, deny public network access on storage, the lifecycle tag rule, the `lab-baseline` initiative, NIST SP 800-53 in audit mode. Not done, carried over: DeployIfNotExists diagnostic settings plus a remediation task (now F1 in [OVERFLOW.md](OVERFLOW.md)).
- W3: Private Link and private DNS. [docs/week-03.md](docs/week-03.md). Storage behind a private endpoint, the private zone, three break/fix drills, the "can't reach X" runbook. Decision recorded in ADR 0003: extend the state account exemption (expires 2027-03-01).

### Week 4 (done)
- F5 NGINX Ingress Controller, hub NVA, private AKS in Terraform, CI allowed to manage the AKS role assignments (ADR 0005), Prometheus and Grafana on the Pi.

### Week 5: secure platform + triage agent v0
- One AKS session: Azure Policy for Kubernetes (deny privileged, require limits, restrict registries), then Key Vault secrets through the CSI driver with workload identity.
- Agent v0: Python, reusing the lab-api image pattern. Read-only ServiceAccount: pods, pod logs, events, Deployments and Services. No Secrets, no ConfigMaps, no Jobs, because the sandbox answers live in ConfigMaps and Jobs.
- Design decision: how the Pi authenticates to the model, and what data is allowed to leave the cluster.

### Week 6: front door + pipeline checks + agent v1
- Plan: [docs/week-06.md](docs/week-06.md).
- The pipeline blocks new Terraform findings. The old ones are frozen in `terraform/.checkov.baseline`, and that list should only get shorter.
- Application Gateway + WAF in front of the AKS app. Break it: failed health probe, blocked request.
- Agent v1: triggered by an alert, scored on the 8 sandbox faults. I diagnose first, then reveal its answer.
- Attack it: put instructions in a pod's log and check that the agent does not follow them.

### Week 7: hybrid in one apply
- Before the build: confirm the home connection can hold an outbound IPsec tunnel through the home router, and price the gateway and resolver.
- pi-gw (strongSwan) to an Azure VPN gateway. Then DNS both ways: Pi pods resolve Azure private zones, and Azure resolves `lab.internal`.
- Foundry on a private endpoint. It needs three private DNS zones, not one. Proof: the agent works from the Pi with public access off.
- This is the longest week. If it runs over, take a second week and use the buffer.

### Week 8: AI platform + Postgres
- API Management in front of the model: managed identity, token limits, logging, chargeback. The token-limit policy does not run on the Consumption tier, so price the others.
- Foundry guardrails and a short Defender for Cloud look, on free tiers or a trial turned off the same session.
- Postgres on the Pi with a backup CronJob, holding agent runs and scores.
- For any real design, check what is available in the target cloud and impact level first.

### Week 9: AZ-700 review
- Practice assessment, then a fix list by exam area.
- HolmesGPT on the same 8 faults, compared with my agent on accuracy, cost, access and upkeep.

### Week 10: capstone
- A reference architecture I could present: context, diagram, decisions, risks, cost, and what would change at a higher impact level.
- Backups (restic to Blob) for the Kuma, Grafana and Postgres data, with one real restore.
- State-account exemption: extend it, or give CI a private path (ADR 0003).

## Ideas not yet scheduled

Moved to [OVERFLOW.md](OVERFLOW.md).

## Credentials: practical notes

- AZ-700 and SC-500 were listed at $165 USD each by third-party sources. Confirm the price on the Microsoft exam page before booking. A failed attempt can be retaken after 24 hours.
- Microsoft revises skills-measured outlines in place at the same URL. AZ-700's current outline is dated July 27, 2026. Re-check the outline before each study block.
- AZ-700 has a free practice assessment on Microsoft Learn. When I checked, SC-500 did not.
- Applied Skills assessments are live labs in Microsoft's environment (about 2 hours; 72 hours between launches). They don't use your Azure budget.