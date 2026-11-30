# Roadmap: Nov 2026 to Feb 2027

Two tracks, one capstone. The Pi cluster is the free Kubernetes gym; Azure is where networking, policy, AKS and AI live. Everything is built from code in this repo.

## Daily rhythm (1 hour, weekdays)

| Day | Focus |
|---|---|
| Mon | **Kubernetes on the Pi cluster**, in bash on `pi-node1`. **30 minutes minimum, every week.** Weeks 1-3: guided walkthroughs. From Week 4: timed replays first, then new material. |
| Tue | **Azure networking / foundation** |
| Wed | **Policy and security** |
| Thu | **Dev + IaC:** Python, Terraform, pipelines, Helm |
| Fri | **Integration:** tie the week together, commit, 15-minute review in `LEARNING.md` |

- **Minimum viable day: 15 minutes.** A short day still counts. A skipped day doesn't reset anything.
- Two missed weeks in a row means cut scope, not quit.
- Weekends are off. One optional catch-up hour.
- The GitHub workflow opens a "Week of ..." issue every Monday and notifies you.
- **Every `docs/week-NN.md` includes a Monday Kubernetes session** (30 to 60 minutes). The plan by week is in the table below. On a light or holiday week, the 30-minute version is the whole commitment.
- **Every week doc marks each part core or overflow.** Core is the week. Overflow may slide into next week without guilt.

## How the Azure side is laid out (since Week 2)

- `terraform/envs/guardrails`: policy and budget. Applied on merge, never destroyed.
- `terraform/envs/lab-core`: **permanent** network (hub, spoke, private DNS zones). Applied on merge.
- `terraform/envs/lab-ephemeral`: **ephemeral** things that bill by the hour (test VM, private endpoints, later AKS). Applied by hand with the `terraform-lab-dispatch` workflow and destroyed every night by `lab-nightly-cleanup`.
- Every resource group carries `lifecycle = ephemeral | permanent`, enforced by Azure Policy. Classification rule and numbers are in [ADR 0002](docs/adr/0002-resource-lifecycle.md): permanent only if idle cost is about $5/month or less each and about $10/month in total.
- Pause the nightly destroy with the repo variable `LAB_KEEP_UNTIL` (UTC date). The job runs at 04:23 UTC, which is the previous evening in US Eastern, so to keep the lab through the night of local date D, set it to D+1.

## Calendar

| Wk | Starts | Focus | Cert / milestone |
|---|---|---|---|
| 0 | Fri Nov 13 | Build the Pi lab (gateway + 3-node HA K3s) | |
| 1 | Mon Nov 16 | Azure foundation: state, budget, OIDC, CI, hub-spoke | |
| 2 | Mon Nov 23 | Azure Policy as code, lifecycle model, lab split *(Thanksgiving week: go light)* | |
| 3 | Mon Nov 30 | Private Link + private DNS break/fix | Applied Skill (networking) |
| 4 | Mon Dec 7 | Private AKS in Terraform | |
| 5 | Mon Dec 14 | AKS security + Azure OpenAI basics | |
| 6 | Mon Dec 21 | Helm as a consumer *(holidays: 30 min/day is fine)* | |
| 7 | Mon Dec 28 | Helm as an author *(holidays)* | |
| 8 | Mon Jan 4 | Lab Console v1 + timed CKA drills | **Book the CKA** |
| 9 | Mon Jan 11 | Board (Grafana) + Scenarios | killer.sh #1 |
| 10 | Mon Jan 18 | Console hardening + kubeadm/HA drills on Azure VMs | killer.sh #2 |
| 11 | Mon Jan 25 | **Sit the CKA** | CKA |
| 12 | Mon Feb 1 | APIM as AI gateway in front of Azure OpenAI | |
| 13 | Mon Feb 8 | "Explain this failure" button + optional RAG | |
| 14 | Mon Feb 15 | Arc, backups, pick the next credential | Decision |

## Monday Kubernetes plan

One session per week, so the commands stay in your hands while the Azure work moves on. Edit freely; the week docs are the source of truth.

| Wk | Monday session (30-60 min) | Pairs with |
|---|---|---|
| 1 | Drills 1-5: Deployment + Service, requests/limits, NetworkPolicy, drain, output formatting | done |
| 2 | Generate YAML with `$do` and `k explain`; namespaces (create vs use); jsonpath and custom-columns reps; rollout and undo | [docs/week-02.md](docs/week-02.md) Part K |
| 3 | Services, DNS and Endpoints: CoreDNS lookups from a pod, break and fix a Service selector, a NetworkPolicy that still allows DNS. Overflow: ConfigMap, Secret and CronJob with a real purpose | [docs/week-03.md](docs/week-03.md) Part K. Pairs with Private Link + private DNS break/fix |
| 4 | **Timed replays begin:** Weeks 1-2 drills on a 20-minute clock, then troubleshooting 1 (Pending, ImagePullBackOff, CrashLoopBackOff) | Private AKS |
| 5 | RBAC and ServiceAccounts: Role/RoleBinding, `auth can-i`, a read-only identity | AKS RBAC, Gatekeeper |
| 6 | Helm as a consumer (see Weeks 6-7 below) | Helm |
| 7 | Helm as an author, plus one Kustomize exercise | Helm |
| 8 | Timed CKA drills: scheduling (taints, affinity, spread) and storage (PV/PVC) | Book the CKA |
| 9 | killer.sh session #1, then fix every miss | killer.sh #1 |
| 10 | killer.sh session #2; etcd backup/restore and `kubeadm upgrade` drills | killer.sh #2 |
| 11 | Light replay only, then sit the exam | CKA |
| 12-14 | 30-minute maintenance: one troubleshooting scenario and one drill from memory each Monday | keeps CKA skills sharp |

Troubleshooting has historically been the heaviest CKA domain, so most timed sessions include at least one broken-cluster scenario. Check the current curriculum weights before leaning on that.

## Week details

### Week 0: Pi lab (Nov 13-15)
Runbook: [docs/pi-lab.md](docs/pi-lab.md). Done when all 4 Pis are up, the cluster has 3 Ready servers booted from SSD, `kubectl` works from your PC, and the fsync test passes on all three drives.

### Week 1: Azure foundation (Nov 16-22)
Checklist: [docs/week-01.md](docs/week-01.md). Remote state, budget alerts, GitHub OIDC with no stored secrets, Terraform CI on pull requests, hub-spoke with NSG and UDR. (In Week 2 the single `envs/lab` folder was split into `lab-core` and `lab-ephemeral`.)

### Week 2: Azure Policy as code (Nov 23-29)
Guide: [docs/week-02.md](docs/week-02.md) and [docs/week-02-lifecycle-modules.md](docs/week-02-lifecycle-modules.md). Shipped:
- Manual `terraform-lab-dispatch` workflow; the lab split into `lab-core` (permanent) and `lab-ephemeral`; modules `tags`, `resource-group`, `linux-vm`; ADR 0002.
- Policy as code in `envs/guardrails`: Allowed locations, a custom "deny public network access on storage" definition, a custom `lifecycle` tag rule on resource groups, and the `lab-baseline` initiative (4 members), enforcing, with an expiring exemption for the state account.
- `lab-nightly-cleanup` (destroy plus tag sweeper, `LAB_KEEP_UNTIL` pause) and a weekly `policy-compliance` report.
- NIST SP 800-53 Rev. 5 assigned in audit mode (G1).
- Not done, carried over: DeployIfNotExists diagnostic settings plus a remediation task (G2).

### Week 3: Private Link and private DNS (Nov 30-Dec 6)
Guide: [docs/week-03.md](docs/week-03.md).
- **Permanent (`lab-core`):** a private-endpoint subnet, the `privatelink.blob.core.windows.net` zone, and links to the hub and spoke VNets.
- **Ephemeral (`lab-ephemeral`):** a storage account with public access disabled (the policy requires it) and a private endpoint with a DNS zone group.
- Prove it from the spoke VM, then break it three ways (unlink the zone, delete the record, reject the connection) and diagnose each. Write the runbook "Can't reach X: the checks I run in order" ([docs/runbooks/cant-reach-x.md](docs/runbooks/cant-reach-x.md)).
- The state account's exemption (expires 2027-03-01) is **not** replaced by a private endpoint this week: CI and the nightly cleanup reach state over the public internet. Friday's ADR records the decision; see Week 14.
- Applied Skills: "Configure secure access to your workloads using Azure networking" (virtual networks, routing, DNS zones, NSGs, Azure Firewall; live lab, 72 hours between launches). Confirm the current price before booking.

### Weeks 4-5: AKS and security
- W4: private AKS in Terraform: Azure CNI Overlay, workload identity, Entra ID RBAC, ACR behind a private endpoint, UDR to a firewall/NVA.
- W5: Azure Policy for Kubernetes (Gatekeeper): deny privileged, require limits, allow only your ACR. Key Vault secrets via the CSI driver with workload identity. Trivy in the pipeline. Thursdays: Azure OpenAI with a private endpoint and managed identity.

### Weeks 6-7: Helm
- W6 (consumer): repos, `helm show values`, install with a values file, upgrade, break, rollback, `helm template`. Prometheus + Grafana on the Pi cluster using the standalone charts (not kube-prometheus-stack, which is heavy for 3 nodes).
- W7 (author): `helm create labconsole`, templating, hooks, dependencies, `helm lint` and `kubeconform` in CI, push to ACR as OCI, install on AKS with Terraform's `helm_release`.
- Do at least one Kustomize exercise too; the CKA may cover it.

### Weeks 8-10: Lab Console and CKA prep
One FastAPI app, two modes: **Board** (full-screen Grafana) and **Console** (buttons that act on the cluster) plus a **Scenarios** panel of break/fix exercises for you and your wife.
- RBAC: read-only ClusterRole cluster-wide, write access only in a `sandbox` namespace. Never cluster-admin.
- Deploys to both clusters from one chart and two values files (`values-pi.yaml`, `values-aks.yaml`).
- CKA: timed drills on Mondays, book the exam in W8, killer.sh sessions in W9 and W10. HA and `kubeadm upgrade` drills run on temporary Azure VMs built with Terraform + cloud-init, then destroyed.

### Week 11: CKA
Sit the exam. Retro in `LEARNING.md`.

### Weeks 12-14: AI, Arc, next step
- W12: APIM in front of Azure OpenAI: token limits, logging, chargeback. Check what's available in your target cloud and impact level before designing anything for work.
- W13: "Explain this failure" button in the Console: send pod events and logs, secrets redacted first, through APIM; show the diagnosis. Optional: private RAG with Azure AI Search.
- W14: Azure Arc connect the Pi cluster, apply Policy for Kubernetes and GitOps (Flux) to it from Azure. restic backups to Blob. Choose the next credential: CKS, SC-500 or AZ-500 (check the exam pages for how they relate), AZ-700, or Terraform Associate.
- W14 also: act on the Week 3 state-account ADR before the exemption expires on 2027-03-01 (extend it, or give CI a private path).

## Credentials: practical notes

- CKA voucher price and validity vary between sources ($395 vs $445; 2 vs 3 years). Confirm on the Linux Foundation page before paying. The Linux Foundation has historically run discounts around Black Friday and Cyber Monday (Nov 27 and Nov 30 this year); vouchers last 12 months, so an early discounted purchase can be scheduled later. Verify the current offer.
- The voucher includes a free retake and two killer.sh sessions. Save them for W9 and W10.
