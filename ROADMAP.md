# Roadmap: Nov 2026 to Feb 2027

Two tracks, one capstone. The Pi cluster is the free Kubernetes gym; Azure is where networking, policy, AKS, databases and AI live. Everything is built from code in this repo. A standing theme from Week 4 on: wire the Pi lab and Azure together wherever it makes sense (deploy to both, link the networks, send data across).

## Daily rhythm (1 hour weekdays, up to 1.5 on Thursday)

| Day | Focus |
|---|---|
| Mon | **Kubernetes and ingress on the Pi cluster**, in bash on `pi-node2`. 30 to 60 minutes, every week. |
| Tue | **AZ-700 track:** Azure networking study plus a lab |
| Wed | **SC-500 track:** Azure Policy, identity and security study plus a lab. Loose: no exam date. |
| Thu | **Build day:** something new that makes the lab more useful or ties the Pi lab to Azure. Python, Terraform, Helm and pipelines get practiced here. Up to 1.5 hours. |
| Fri | **Integration:** tie the week together, commit, 15 minutes in `docs/learning/week-NN.md` |

- **Minimum viable day: 15 minutes.** A short day still counts. A skipped day doesn't reset anything.
- Two missed weeks in a row means cut scope, not quit.
- Weekends are off. One optional catch-up hour.
- **Spill rule:** if a Thursday build runs long, the rest goes to the weekend hour. It never takes Tuesday or Wednesday study time.
- The GitHub workflow opens a "Week of ..." issue every Monday and notifies you.
- Every `docs/week-NN.md` includes a Monday Kubernetes session, a Thursday build, and marks each part **core** or **overflow**. Core is the week. Overflow may slide into next week without guilt.

## How plans and logs work

- **Plan:** `docs/week-NN.md`. Claude writes and replaces these.
- **Log:** `docs/learning/week-NN.md`. Yours. Claude never overwrites it. Each Monday Claude gives a pre-filled skeleton (from `docs/learning/_template.md`), and each Friday 3-5 lines to paste.
- **`LEARNING.md`:** only what spans weeks: the index, the benchmarks, the commands cheat sheet, and the "at work I would check first" list.

## Certification direction (decided 2026-12-03)

- **CKA: not pursuing.** Kubernetes stays a learning focus, with short timed drills for fluency but no exam, no killer.sh, no kubeadm upgrade drills. Etcd snapshot and restore stays, because this cluster has an etcd history.
- **AZ-700 (Azure Network Engineer Associate) is the exam to book.** Book it when a free Microsoft practice assessment comes back comfortably above passing. First check around Week 8. Target sit window: Jan 25 to Feb 21, flexible.
- **SC-500 (Cloud and AI Security Engineer Associate) is a loose, when-ready goal.** No date. Wednesdays build toward it. It overlaps AZ-700 in network security and Private Link.
- **Applied Skills:** free and worth doing alongside. Done: Configure secure access to your workloads using Azure networking (last year). The AKS one is retired. Candidates already in the Microsoft Learn collection: Deploy and configure Azure Monitor; Secure storage for Azure Files and Azure Blob Storage; Secure AI solutions in the cloud; and for databases, Configure and migrate to Azure Database for PostgreSQL, Migrate SQL Server workloads to Azure SQL Database, Develop data-driven applications by using Azure SQL Database. Do the PostgreSQL one before Week 10. Picks are made on Fri Dec 4.
- **Not targets:** AZ-500 is retired (SC-500 replaces it). AZ-400 and the DevOps Engineer Expert certification retire on 2027-02-01. AZ-204 became AI-200.
- **Keep renewing** AZ-104 and AZ-305: associate and expert certifications renew free every year with an online assessment.
- **Databases** are a stated growth area: the Applied Skills above plus builds in Weeks 8 and 10.

## How the Azure side is laid out (since Week 2)

- `terraform/envs/guardrails`: policy and budget. Applied on merge, never destroyed.
- `terraform/envs/lab-core`: **permanent** network (hub, spoke, private DNS zones). Applied on merge.
- `terraform/envs/lab-ephemeral`: **ephemeral** things that bill by the hour (test VM, private endpoints, AKS, gateways). Applied by hand with the `terraform-lab-dispatch` workflow and destroyed every night by `lab-nightly-cleanup`.
- Every resource group carries `lifecycle = ephemeral | permanent`, enforced by Azure Policy. Classification rule and numbers are in [ADR 0002](docs/adr/0002-resource-lifecycle.md): permanent only if idle cost is about $15 per resource or less and about $30 in total (scaled 3x with the $150 monthly budget).
- Pause the nightly destroy with the repo variable `LAB_KEEP_UNTIL` (UTC date). The job runs at 04:23 UTC, which is the previous evening in US Eastern, so to keep the lab through the night of local date D, set it to D+1.

## Cost watch

- Hourly billers: Azure Firewall, VPN gateway, Application Gateway, Azure Database for PostgreSQL. All of them go in `lab-ephemeral` and get priced before the build. VPN gateways take a long time to provision, so plan the apply, not the clock.
- Azure Monitor managed Prometheus bills by samples ingested plus query samples processed; retention (18 months) is included. Samples per month are about active series x (43,200 / scrape interval in minutes). Filter series before sending anything.
- Azure Managed Grafana bills per hour (Standard tier) plus per active user, with a 30-day free period for the first instance. Confirm both in the Azure pricing calculator. The Microsoft price tables did not render when I checked, so no dollar figures here are verified.

## Calendar

| Wk | Starts | Azure focus (Tue AZ-700, Wed SC-500) | Thursday build | Milestone |
|---|---|---|---|---|
| 0 | Fri Nov 13 | Build the Pi lab (gateway + 3-node HA K3s) | | done |
| 1 | Mon Nov 16 | Azure foundation: state, budget, OIDC, CI, hub-spoke | | done |
| 2 | Mon Nov 23 | Azure Policy as code, lifecycle model, lab split | | done |
| 3 | Mon Nov 30 | Private Link + private DNS break/fix | Pulse, Kuma, Homepage, Headlamp, Tailscale, Healthchecks, Lab API | done Dec 3 |
| 4 | Mon Dec 7 | Private AKS in Terraform. AZ-700: core networking review. SC-500: Entra and RBAC | Prometheus + Grafana on the Pi (Helm, standalone charts) | node1 rejoined |
| 5 | Mon Dec 14 | AKS security + Azure OpenAI basics. AZ-700: network security (NSG, Firewall policy). SC-500: Policy for Kubernetes, Key Vault CSI | Grafana dashboards, F5 controller metrics, threshold alerts to #lab-alerts | |
| 6 | Mon Dec 21 | Helm as a consumer *(holidays: 30 min/day is fine)*. AZ-700: DNS (Azure DNS, private zones, DNS Private Resolver) | Azure spend card on Homepage | |
| 7 | Mon Dec 28 | Helm as an author *(holidays)*. AZ-700: Load Balancer vs Application Gateway vs Front Door vs Traffic Manager, on paper | Helm chart for lab-api | |
| 8 | Mon Jan 4 | AZ-700: Application Gateway + WAF lab. SC-500: storage and database security | Postgres on the Pi behind lab-api | AZ-700 free practice assessment #1 |
| 9 | Mon Jan 11 | AZ-700: site-to-site VPN. SC-500: Defender for Cloud posture (price first) | pi-gw to Azure site-to-site VPN | |
| 10 | Mon Jan 18 | AZ-700: hybrid DNS, ExpressRoute and Virtual WAN concepts, Network Watcher | Azure Database for PostgreSQL on a private endpoint, reached from the Pi over the VPN | |
| 11 | Mon Jan 25 | AZ-700 review: practice assessment, fix every miss | Lab Console v1 (Board + Console) | **Book AZ-700** when scores allow |
| 12 | Mon Feb 1 | APIM as AI gateway in front of Azure OpenAI. SC-500: AI workload security | Console hardening + Scenarios panel | AZ-700 sit window |
| 13 | Mon Feb 8 | "Explain this failure" button + optional RAG | Continue | AZ-700 sit window |
| 14 | Mon Feb 15 | Arc, backups, pick the next credential | Arc + Flux on the Pi cluster, restic backups to Blob | Decision |

Edit freely. The week docs are the source of truth. Weeks 4 to 14 are a first draft and will move as cost checks and practice scores come in.

## Monday Kubernetes and ingress plan

One session per week, so the commands stay in your hands. Ingress practice uses the F5 NGINX Ingress Controller (open source, `nginx.org`), plain Ingress resources, and one controller per group scoped by namespace label. The IngressClass must exist before the controller starts.

| Wk | Monday session (30-60 min) | Pairs with |
|---|---|---|
| 4 | Install the F5 NGINX controller with Helm (pinned chart), its own IngressClass, scoped with `-watch-namespace-label`. Route one app. Decide how it coexists with Traefik on K3s | Private AKS |
| 5 | Second controller, second class, second namespace label. Prove each ignores the other's Ingresses. Break it: omit `ingressClassName`; two controllers claiming one class | AKS RBAC, Gatekeeper |
| 6 | Helm as a consumer on the controller values: install, upgrade, break, rollback, `helm template` | Helm |
| 7 | Helm as an author, plus one Kustomize exercise | Helm |
| 8 | NetworkPolicy between the ingress namespace and apps, TLS Secret, 502/503 diagnosis (no endpoints, wrong port). Timed replay of an earlier drill | Application Gateway |
| 9 | RBAC and ServiceAccounts: Role/RoleBinding, `auth can-i`, a read-only identity. Optional: Gateway API hello world (check which implementation runs on K3s) | VPN |
| 10 | Troubleshooting: Pending, ImagePullBackOff, CrashLoopBackOff, ingress errors | Hybrid |
| 11 | etcd snapshot and restore drill, light replay | AZ-700 review |
| 12-14 | 30-minute maintenance: one scenario and one drill from memory each Monday | keeps fluency |

## Week details

### Weeks 0-3 (done)
- W0: Pi lab. Runbook: [docs/pi-lab.md](docs/pi-lab.md).
- W1: Azure foundation. Checklist: [docs/week-01.md](docs/week-01.md). Remote state, budget, GitHub OIDC with no stored secrets, Terraform CI, hub-spoke with NSG and UDR.
- W2: Azure Policy as code. [docs/week-02.md](docs/week-02.md) and [docs/week-02-lifecycle-modules.md](docs/week-02-lifecycle-modules.md). Allowed locations, deny public network access on storage, the lifecycle tag rule, the `lab-baseline` initiative, NIST SP 800-53 in audit mode. Not done, carried over: DeployIfNotExists diagnostic settings plus a remediation task (G2).
- W3: Private Link and private DNS. [docs/week-03.md](docs/week-03.md). Storage behind a private endpoint, the private zone, three break/fix drills, the "can't reach X" runbook. Decision recorded in ADR 0003: extend the state account exemption (expires 2027-03-01).

### Weeks 4-5: AKS and security
- W4 (core): private AKS in Terraform: Azure CNI Overlay, workload identity, Entra ID RBAC, ACR behind a private endpoint, UDR to a firewall/NVA. Overflow: node1 rejoin if not done Friday.
- W5 (core): Azure Policy for Kubernetes (Gatekeeper): deny privileged, require limits, allow only your ACR. Key Vault secrets via the CSI driver with workload identity. Trivy in the pipeline. Azure OpenAI with a private endpoint and managed identity.
- Thursday builds: Prometheus, node-exporter, kube-state-metrics and Grafana on the Pi cluster using standalone charts (not kube-prometheus-stack, which is heavy for the Pis). Then dashboards, F5 controller metrics (port 9113 once enabled) and threshold alerts into `#lab-alerts`. Kuma and Healthchecks stay the up/down monitors.

### Weeks 6-7: Helm
- W6 (consumer): repos, `helm show values`, values files, upgrade, break, rollback, `helm template`. You already used Helm for Tailscale and Headlamp, so this week is shorter than first planned.
- W7 (author): `helm create`, templating, hooks, dependencies, `helm lint` and `kubeconform` in CI, push to ACR as OCI. Build: a chart for lab-api.

### Weeks 8-11: AZ-700 labs, databases, hybrid
- W8: Application Gateway + WAF lab (ephemeral). Build: Postgres on the Pi behind lab-api, with a backup CronJob and a Grafana datasource.
- W9-10: site-to-site VPN from pi-gw (strongSwan) to an Azure VPN gateway, plus hybrid DNS between `lab.internal` and the private zones. Build: Azure Database for PostgreSQL on a private endpoint, reached from a Pi pod over the VPN. Both are ephemeral; price first.
- W11: AZ-700 practice assessment and a fix list. Build: Lab Console v1 (Board and Console). RBAC: read-only ClusterRole cluster-wide, write access only in a `sandbox` namespace. Never cluster-admin.

### Weeks 12-14: AI, Arc, next step
- W12: APIM in front of Azure OpenAI: token limits, logging, chargeback. Check what's available in your target cloud and impact level before designing anything for work.
- W13: "Explain this failure" button in the Console: pod events and logs, secrets redacted first, through APIM. Optional: private RAG with Azure AI Search.
- W14: Azure Arc connect the Pi cluster, Policy for Kubernetes and GitOps (Flux) applied from Azure (check Arc extension pricing and Pi memory first). restic backups to Blob. Choose the next credential: SC-500 date, Terraform Associate, or another Azure one.
- W14 also: act on the Week 3 state-account ADR before the exemption expires on 2027-03-01 (extend it, or give CI a private path).

## Ideas not yet scheduled

- Azure alerts to Discord plus a budget kill switch at 100% actual that deletes `lifecycle=ephemeral` groups. Wrinkle: Function apps need a storage account and lab-baseline forbids public access on storage. Options: exemption with expiry, Logic App, or VNet integration with private endpoints. Write an ADR first.
- Pi metrics sent to Azure Monitor managed Prometheus (price check first).
- Scenario generator: a CronJob breaks something in a sandbox namespace, Discord posts the symptom, a check script posts when it's fixed.
- Gateway API exploration beyond the Week 9 hello world.

## Credentials: practical notes

- AZ-700 and SC-500 were listed at $165 USD each by third-party sources. Confirm the price on the Microsoft exam page before booking. A failed attempt can be retaken after 24 hours.
- Microsoft revises skills-measured outlines in place at the same URL. AZ-700's current outline is dated July 27, 2026. Re-check the outline before each study block.
- AZ-700 has a free practice assessment on Microsoft Learn. When I checked, SC-500 did not.
- Applied Skills assessments are live labs in Microsoft's environment (about 2 hours; 72 hours between launches). They don't use your Azure budget.