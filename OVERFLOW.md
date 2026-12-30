# Overflow: the side-quest list

Optional builds for when I have the interest and the time. This is separate from the main plan in [ROADMAP.md](ROADMAP.md).

**Rules**
- Nothing in the roadmap waits on anything here, and nothing here has a due date.
- **Moved to the main plan** means it is no longer optional: H1, H2, H3, F8, F3 and I2 are now in Weeks 6 to 10 of the roadmap. Tick them here when they are done.
- Tick a box by changing `[ ]` to `[x]`. Add, delete or reorder freely. IDs never get reused, so gaps are fine.
- Each TL;DR is the shape of the job, not a full runbook. Look up current versions and prices before building.
- Anything in Azure that bills by the hour goes in `lab-ephemeral`, so the nightly destroy catches it.

**Labels**
- **Size:** S = 30 min or less. M = about an hour. L = several sessions.
- **Cost:** free, $ = small for one session, $$ = bills hourly, so price it first.

## Quick picks

| I have... | Try |
|---|---|
| 15-30 minutes | B1, C3, G1 |
| An hour | B4, C1, D2, H4 |
| A weekend hour or two | B8, C6, E1 |
| An itch to design, not build | K1, K2, K3 |
| Something to show off | C2, D6, J2 |

---

## A. Loose ends and cleanup

- [x] **A1. Run one full random scenario** · S · free
  - **TL;DR:** Headlamp > sandbox > CronJobs > `scenario-run` > Spawn Job. Read the symptom in Discord, diagnose with `kubectl`, fix it, wait for the bot.
  - **Done when:** Discord says "Sandbox fixed" for a fault you did not choose.
- [x] **A2. Prove whether K3s enforces NetworkPolicy** · S · free
  - **TL;DR:** From a throwaway pod in `sandbox`, `curl` the `web` Service. Apply a deny-all ingress policy, curl again, delete the policy, curl a third time.
  - **Done when:** You see works, times out, works. If the middle one still works, enforcement is off. Week 8 Monday needs this answer, so it gets covered there if you skip it here.
- [x] **A3. Close the lab-api CI gap** · M · free
  - **TL;DR:** Tests only import `summary.py`. Add a `pip install -r requirements.txt` step to `lab-api.yml`, then a test that imports `app.main`. Check that the import does not need a live cluster; if it does, move the client setup into a startup function.
  - **Done when:** A deliberate typo in `main.py` turns the PR red.
- [x] **A4. Repo tidy** · S · free
  - **TL;DR:** Delete the leftover `k8s/wow/create-kuma-push-secret.sh`. Compare root `pi-lab.md` with `docs/pi-lab.md` (they differ) and keep one. Update `README.md` (it still says `azure-lab` and points at Week 3). Update `.github/weekly-template.md` (old weekly shape, says pi-node1). Delete `Claude outputs/` if you no longer need it.
  - **Done when:** A friend landing on the README finds the current week in one click.
- [x] **A5. Pin the floating image tags** · S · free
  - **TL;DR:** `homepage` runs `:latest` and one manifest uses `nginx:stable`. Read the running version, pin that exact tag, apply.
  - **Done when:** `grep -rnE 'image:.*(latest|stable)' k8s` returns nothing.
- [x] **A6. Re-run the node1 disk test** · S · free
  - **TL;DR:** p99.9 spiked to 68-85 ms while node1 was settling after the rejoin. Run `etcd-fsync-test.sh` again while it is idle, and count slow-request warnings in `journalctl -u k3s`.
  - **Done when:** The new numbers are in the benchmarks table in `LEARNING.md`.
- [x] **A7. Watch a node go NotReady** · S · free
  - **TL;DR:** Run `kubectl get nodes -w` in a second session. Shut node3 down instead of rebooting it, wait about a minute, then power it back on.
  - **Done when:** You saw NotReady while the API kept answering.
- [ ] **A8. Kuma scheduler check** · S · free
  - **TL;DR:** Today the watchdog only proves that Kuma's web server answers. Add a Kuma HTTP monitor that calls the Healthchecks ping URL, so the ping stops if Kuma's scheduler dies.
  - **Done when:** Pausing that monitor triggers an outside alert.
- [x] **A9. Bring all GitHub Actions to one version** · S · free
  - **TL;DR:** The workflows mix `actions/checkout@v4` and `@v6`. Move them to the current major. Or do H2 and let a bot handle it.
  - **Done when:** Every workflow passes on the same major version.

## B. Kubernetes and the Pi cluster

- [ ] **B1. PodDisruptionBudgets and spread** · S · free
  - **TL;DR:** Give the sandbox `web` app a PDB with `minAvailable: 1` and a topology spread across nodes. Drain a node and watch the order pods move.
  - **Done when:** A drain never takes both replicas down.
- [ ] **B2. ResourceQuota and LimitRange** · S · free
  - **TL;DR:** Add both to `sandbox`. Deploy something with no limits, then something over quota, and read the two different results.
  - **Done when:** You can explain which one sets defaults and which one says no.
- [ ] **B3. Pod Security Admission** · S · free
  - **TL;DR:** Label each namespace `pod-security.kubernetes.io/warn=restricted`, read the warnings, fix one app, then set `enforce` on that namespace only.
  - **Done when:** A privileged pod is refused there and everything else still runs.
- [ ] **B4. ValidatingAdmissionPolicy** · M · free
  - **TL;DR:** Built-in admission rules written in CEL, with no extra controller. Write "no `:latest` tags", bind it in Audit or Warn, then switch to Deny.
  - **Done when:** `kubectl apply` of a `:latest` image is refused with your message. Compare it with Azure Policy for Kubernetes from Week 5.
- [ ] **B5. HorizontalPodAutoscaler** · M · free
  - **TL;DR:** Set CPU requests on `web`, create an HPA (2 to 6 replicas, 50% CPU), and generate load with a loop of curl pods.
  - **Done when:** Replicas climb and fall, and you can explain the scale-down delay.
- [ ] **B6. StatefulSet by hand** · M · free
  - **TL;DR:** Deploy a 3-replica StatefulSet with a headless Service and volume claim templates. Delete a pod and check that its name and data come back.
  - **Done when:** You can say when a Deployment is the wrong choice.
- [ ] **B7. Gateway API hello world** · M · free
  - **TL;DR:** Traefik has a Gateway API provider. Enable it through the K3s Traefik config, then create a Gateway and an HTTPRoute for one app beside its existing Ingress.
  - **Done when:** One hostname works through an HTTPRoute, and you can say what the platform team owns versus the app team.
- [ ] **B8. cert-manager with a private CA** · M · free
  - **TL;DR:** Install the Helm chart. Create a self-signed root, then a CA issuer. Annotate one `lab.internal` Ingress and trust the root on your PC.
  - **Done when:** `https://home.lab.internal` has no browser warning. This is the pattern for networks with their own PKI.
- [ ] **B9. Replicated storage with Longhorn** · L · free
  - **TL;DR:** `local-path` pins a volume to one node. Check Longhorn's current requirements and Pi memory first, install it, move only the Grafana volume, then drain the node that hosts it.
  - **Done when:** Grafana comes back on another node with its dashboards.
  - **Watch out:** Replication adds writes to the same SSDs etcd uses. Re-run the disk test afterwards.
- [ ] **B10. K3s version upgrade** · M · free
  - **TL;DR:** Take an etcd snapshot, read the release notes, then upgrade one node at a time with the pinned version and wait for Ready between each.
  - **Done when:** All three nodes show the new version and Kuma logged no API outage.
- [ ] **B11. Kubernetes audit logging** · M · free
  - **TL;DR:** Write an audit policy (metadata only for Secrets, request bodies for RBAC changes) and add the K3s apiserver args on one node at a time.
  - **Done when:** You can find who read a Secret and when.
- [ ] **B12. CIS benchmark with kube-bench** · M · free
  - **TL;DR:** Run kube-bench as a Job using the K3s profile. Pick three failures: fix one, accept one in writing, and prove one does not apply.
  - **Done when:** There is a short findings table in `docs/`. It is good practice for security control write-ups.
- [ ] **B13. Headlamp sign-in through Entra ID** · L · free
  - **TL;DR:** Register an app in Entra, add the OIDC args to the K3s apiserver on one node at a time, and map an Entra group to a ClusterRoleBinding. Keep the token login as break-glass.
  - **Done when:** You sign in with Entra and can delete the permanent cluster-admin token.
- [ ] **B14. Vaultwarden** · M · free
  - **TL;DR:** Only after the Week 10 backups work. Deploy it on the tailnet only, include it in the backup, and keep an offline export of the vault.
  - **Done when:** You have restored it once from backup.
- [ ] **B15. More sandbox scenarios** · M · free
  - **TL;DR:** Add faults to `scenarios.sh`: wrong ingress class, bad resource quota, expired TLS Secret, broken init container, missing RBAC. Each needs a break step, a symptom and a cause.
  - **Done when:** The new faults appear in the random draw. They also become new test cases for the triage agent.
- [ ] **B16. Surprise drills** · S · free
  - **TL;DR:** Unsuspend `scenario-run` with a schedule such as twice a week during lab hours. Discord tells you when something breaks.
  - **Done when:** You fixed a fault you did not start.
- [ ] **B17. Rebuild-the-cluster drill** · L · free
  - **TL;DR:** Write the full rebuild order from the repo, then test it on one namespace: delete it, restore Secrets from Bitwarden, run `apply.sh`.
  - **Done when:** The runbook has real timings and every surprise you hit.
- [ ] **B18. Rolling node updates** · L · free · after J13
  - **TL;DR:** A script that updates one node at a time: check that all three nodes are Ready, take an etcd snapshot, drain, update, reboot, wait for Ready, uncordon, then the next. It stops at the first failure. Run it by hand from outside the cluster first, and add a button only once it is boring. For K3s itself, compare it with the system-upgrade-controller (see B10).
  - **Done when:** All three nodes are updated in one run with the API up throughout, and a node that does not come back stops the run.

## C. Monitoring and observability

- [ ] **C1. lab-api `/metrics` endpoint (next lab-api release)** · M · free
  - **TL;DR:** Add `prometheus-client`, expose `/metrics`, and annotate the Service so Prometheus scrapes it. Raise `newTag` in `k8s/lab-api-image/kustomization.yaml`.
  - **Done when:** Prometheus shows the target up and one custom gauge in Grafana.
- [ ] **C2. WoW Mythic+ score graph** · M · free · needs C1
  - **TL;DR:** Port the Raider.IO call in `wow.sh` to Python and publish one gauge per character. Refresh it on a timer, not on every scrape.
  - **Done when:** Grafana shows score over time. Prometheus keeps only 7 days, so use the Postgres database from Week 8 if you want a whole season.
- [ ] **C3. SSD and Pi temperature panels** · S · free
  - **TL;DR:** node-exporter already publishes hwmon and thermal metrics on most boards. Look for `node_hwmon_temp_celsius` or `node_thermal_zone_temp`, then add one panel.
  - **Done when:** Temperature for all three nodes is on one graph.
- [ ] **C4. Grafana dashboards as code** · M · free
  - **TL;DR:** Export dashboards as JSON to `k8s/monitoring/dashboards/`, load them through a ConfigMap and the chart's dashboard provider.
  - **Done when:** Deleting the Grafana volume loses no dashboards.
- [ ] **C5. F5 controller metrics** · S · free
  - **TL;DR:** Enable Prometheus metrics in the chart values (port 9113), confirm with `helm template | grep`, then add a scrape.
  - **Done when:** You can graph requests and 5xx for the F5 controller.
- [ ] **C6. Logs with Loki** · M · free
  - **TL;DR:** Install Loki in single-binary mode with short retention, plus Grafana Alloy as the collector. Add the data source to Grafana.
  - **Done when:** You can jump from a metric spike to the logs at that minute. The triage agent can query it too.
  - **Watch out:** Check memory first. Kubernetes keeps only recent logs, so this is where past failures would live.
- [ ] **C7. Traces with OpenTelemetry** · L · free
  - **TL;DR:** Instrument lab-api with the OpenTelemetry Python packages, run a small collector, and send traces to Tempo or Application Insights.
  - **Done when:** One API call shows its Kubernetes calls as child spans.
- [ ] **C8. Define an SLO** · M · free
  - **TL;DR:** Pick lab-api availability. Write a target (99% over 7 days), a Prometheus query for it, and an error-budget panel.
  - **Done when:** You can say how much downtime is left this week. SLOs are an architect's topic, so this one is worth more than it looks.
- [ ] **C9. Pi metrics in Azure Monitor managed Prometheus** · M · $
  - **TL;DR:** Create an Azure Monitor workspace, use remote write from the Pi, and drop most series with relabel rules before sending. Billing is by samples ingested, so estimate series x scrapes first.
  - **Done when:** The same query gives the same answer in both places, and you have noted the cost.
- [ ] **C10. Azure Managed Grafana trial** · M · $$
  - **TL;DR:** Check the current free-trial terms, create one instance, connect it to Azure Monitor, rebuild one dashboard and compare it with the Pi's Grafana.
  - **Done when:** You have half a page on when you would pay for it.
- [ ] **C11. Grafana starter alerts, kept in git** · M · free
  - **TL;DR:** Disk over 80%, available memory under 10%, node temperature over 75 C, a stuck rollout, and exporter gone with `absent()`. Send them to Discord and load them from `k8s/monitoring/` instead of clicking them together.
  - **Done when:** Each one has fired once on purpose, and the rules come back after the Grafana volume is deleted.

## D. AI and agents

The triage agent itself is in the main plan. These extend it.

- [ ] **D1. Agent cost and latency panel** · S · free
  - **TL;DR:** Log tokens, model and seconds for each run. Graph cost per investigation.
  - **Done when:** You can state the average cost of one diagnosis.
- [ ] **D2. Model bake-off** · M · $
  - **TL;DR:** Run the same scenario set through a small, a medium and a large model. Compare correct cause, tokens and time.
  - **Done when:** You can defend the cheapest model that is good enough.
- [ ] **D3. Runbook-aware agent (RAG, the simple way)** · M · $
  - **TL;DR:** Before adding a vector database, put the matching runbook from `docs/runbooks/` straight into the prompt. Measure whether scores improve.
  - **Done when:** You know if retrieval helps before paying for it.
- [ ] **D4. RAG with Azure AI Search** · L · $$ · after D3
  - **TL;DR:** Index `docs/` in Azure AI Search, retrieve the top passages, and make the agent cite the file it used. Destroy the service afterwards.
  - **Done when:** Answers name a real file, and "I don't know" happens when nothing matches.
- [ ] **D5. MCP server for the lab** · M · free
  - **TL;DR:** Use the Python MCP SDK to expose three read-only tools: node status, pod events, a Prometheus query. Reuse lab-api code.
  - **Done when:** An MCP client can answer "which pods restarted today?" using only your tools.
- [ ] **D6. "Explain this failure" button** · M · $ · pairs with J1
  - **TL;DR:** An endpoint takes a namespace and pod, gathers events and logs, redacts secrets, calls the model and returns a short explanation.
  - **Done when:** It explains an ImagePullBackOff from your phone.
- [ ] **D7. Agent proposes a fix as a pull request** · L · $
  - **TL;DR:** Let the agent open a draft PR with a manifest change, using a token limited to this repo. A human merges. It never gets write access to the cluster.
  - **Done when:** One sandbox fault is fixed through a PR you reviewed.
- [ ] **D8. Terraform plan reviewer** · M · $
  - **TL;DR:** In a PR workflow, turn the plan into JSON, strip sensitive values, and ask a model for destroys, public exposure and cost risks. Post it as a comment. Advisory only.
  - **Done when:** It catches a deliberately risky plan. Compare it with H1, which gives the same answer every time.
- [ ] **D9. Local model on a Pi** · M · free
  - **TL;DR:** Run Ollama with a very small model on one node, with memory limits so etcd is safe. Give it the same test cases.
  - **Done when:** You have real numbers for "can we do this disconnected?" Expect it to be slow. That is a useful result for air-gapped designs.
- [ ] **D10. Foundry Agent Service version** · M · $
  - **TL;DR:** Rebuild the triage agent on the hosted Agent Service with the same tools. Compare identity, networking, logging and lock-in.
  - **Done when:** You have a one-page "self-hosted loop vs managed agent" comparison.
- [ ] **D11. Two-agent review** · M · $
  - **TL;DR:** One agent diagnoses and a second tries to disprove it using the same evidence. Score against the single agent.
  - **Done when:** You know if the second agent earns its cost.
- [ ] **D12. Azure daily-brief agent** · M · $
  - **TL;DR:** A scheduled job runs the queries in the "check first" list in `LEARNING.md` with a Reader identity. The model summarizes only what changed. Post to Discord.
  - **Done when:** You read one short message instead of opening ten blades.

## E. Azure networking

- [ ] **E1. AKS egress through the NVA (ADR 0004, Option B)** · M · $
  - **TL;DR:** Create `rt-spoke1-aks` with a default route to 10.60.1.4 and attach it to the AKS subnet. Extend the NVA's MASQUERADE rule to 10.61.3.0/24. Apply the NVA first, set `aks_outbound_type = "userDefinedRouting"`, then apply the cluster.
  - **Done when:** A pod's `curl ifconfig.me` shows the NVA's IP. Then stop the NVA and watch what breaks.
- [ ] **E2. East-west inspection** · M · $
  - **TL;DR:** Send app-subnet to AKS-subnet traffic through the NVA with more specific routes in both directions. Prove symmetry with `tcpdump`.
  - **Done when:** You can show one flow in the capture, and what happens when only one direction is routed.
- [ ] **E3. Azure Firewall for one evening** · M · $$
  - **TL;DR:** Price it first. Deploy the cheapest SKU that supports your test, move the default route to it, write one network rule and one application rule, then read the logs. Destroy it the same night.
  - **Done when:** You can compare it with the Linux NVA on cost, effort and features.
- [ ] **E4. Second spoke** · M · free
  - **TL;DR:** Add `vnet-spoke2` (10.62.0.0/16) with peering to the hub. Try to reach spoke1, fail, then fix it with routes through the NVA.
  - **Done when:** You can explain why peering is not transitive.
- [ ] **E5. Azure Virtual Network Manager** · M · $
  - **TL;DR:** Group the VNets, deploy a hub-spoke connectivity configuration, then a security admin rule that blocks SSH from the internet. Try to override it with an NSG.
  - **Done when:** You can explain the order in which admin rules and NSG rules apply. It is on the AZ-700 outline.
- [ ] **E6. VNet flow logs and traffic analytics** · M · $
  - **TL;DR:** Enable flow logs on one VNet to a storage account, add Traffic Analytics, generate traffic, and query the denied flows. Check it against the storage policy first.
  - **Done when:** You find a blocked connection from the logs alone.
- [ ] **E7. Azure Front Door in front of a private origin** · M · $$
  - **TL;DR:** Price Front Door Premium first, because Private Link origins need it. Connect it to an internal load balancer through a Private Link service.
  - **Done when:** The app is reachable worldwide while the origin has no public IP.
- [ ] **E8. Publish your own Private Link service** · M · $
  - **TL;DR:** Put a Standard internal load balancer in front of a VM, create a Private Link service on it, and consume it from another VNet with a private endpoint.
  - **Done when:** You have been both provider and consumer.
- [ ] **E9. Virtual WAN** · L · $$
  - **TL;DR:** Price the hub first. Build one hub with two VNet connections, compare effective routes with your hand-built hub-spoke, then destroy it.
  - **Done when:** You have three reasons to pick it and three not to.
- [ ] **E10. NAT Gateway** · S · $$
  - **TL;DR:** Attach one to a test subnet and check the outbound IP. Compare it with load balancer egress and NVA egress.
  - **Done when:** You can explain SNAT port exhaustion and which option fixes it.
- [ ] **E11. BGP over the Pi tunnel** · L · $$ · after Week 7
  - **TL;DR:** Use a VPN gateway SKU that supports BGP, run FRR on pi-gw, and replace the static routes. Add a new Pi-side prefix and watch Azure learn it.
  - **Done when:** A new route appears in the Azure effective routes with no Terraform change.
- [ ] **E12. Azure Bastion** · S · $$
  - **TL;DR:** Check which SKUs exist and what they cost. Connect to the spoke VM with no public IP. Compare with `az vm run-command` and Tailscale.
  - **Done when:** You know which access method you would standardize on.

## F. Azure security and governance

- [ ] **F1. DeployIfNotExists diagnostic settings** · M · $ · carried over from Week 2 (G2)
  - **TL;DR:** Create a small Log Analytics workspace with a daily cap. Assign a built-in "deploy diagnostic settings" policy with a managed identity, then run a remediation task on an existing resource.
  - **Done when:** A resource you did not touch starts sending logs.
- [ ] **F2. Pin Defender plans to Free in Terraform** · S · free
  - **TL;DR:** Add `azurerm_security_center_subscription_pricing` for each plan with tier Free in `guardrails`.
  - **Done when:** The plan is clean, and a plan turned on by hand shows up as drift.
- [ ] **F3. Split the CI identity into plan and apply** · M · free · moved to the main plan, Week 9
  - **TL;DR:** Create a second identity with Reader plus state access, trusted only for `pull_request`. Limit the Contributor identity to the `main` branch or a protected environment. Revise ADR 0007 to match.
  - **Done when:** A PR workflow cannot change anything in Azure, and you proved it by trying.
- [ ] **F4. Privileged Identity Management** · S · check license
  - **TL;DR:** Needs Entra ID P2 or a trial. Make your own Owner role eligible instead of active, with MFA and a reason.
  - **Done when:** You activate the role for an hour and it expires by itself. Set up F5 first.
- [ ] **F5. Break-glass account** · S · free
  - **TL;DR:** Create one cloud-only admin with a long password stored offline and a hardware key or passkey. Alert on every sign-in.
  - **Done when:** You tested it once and the alert fired.
- [ ] **F6. Azure Container Registry with a private endpoint** · M · $$
  - **TL;DR:** Private endpoints need the Premium tier, so price it. Import one image, give the AKS kubelet identity AcrPull, and disable public access.
  - **Done when:** AKS pulls the image and your PC cannot.
- [ ] **F7. Signed images** · M · free
  - **TL;DR:** Sign the lab-api image in GitHub Actions with cosign keyless signing. Verify it by hand, then enforce it with an admission policy in `sandbox`.
  - **Done when:** An unsigned image is refused.
- [ ] **F8. SBOM and vulnerability scan** · M · free · moved to the main plan, Week 8
  - **TL;DR:** Add Trivy to `lab-api.yml` after the image build. Produce an SBOM as an artifact and fail on fixable critical findings.
  - **Done when:** A PR using an old base image fails with a readable reason.
- [ ] **F9. Microsoft Sentinel starter** · M · $
  - **TL;DR:** Check the free-trial terms. Enable it on a capped workspace, connect Azure Activity, and write one rule: a new role assignment outside CI.
  - **Done when:** Granting yourself a role creates an incident.
- [ ] **F10. Policy tests in CI** · M · free
  - **TL;DR:** Write a workflow that tries to create a non-compliant resource (wrong region, no lifecycle tag) and passes only if Azure denies it.
  - **Done when:** Weakening a policy turns CI red.
- [ ] **F11. Customer-managed keys** · M · $
  - **TL;DR:** Create a Key Vault with purge protection, a key and a managed identity, then point a lab storage account at the key. Disable the key and watch access fail.
  - **Done when:** You can explain what the customer controls and what can go wrong. Purge protection cannot be turned off, so use a throwaway vault name.
- [ ] **F12. Entra Conditional Access in report-only mode** · S · check license
  - **TL;DR:** Create a policy that requires phishing-resistant MFA for admins, set to report-only. Read the results after a few sign-ins.
  - **Done when:** You can say who it would have blocked.
- [ ] **F13. Map lab controls to NIST 800-53** · M · free
  - **TL;DR:** Pick 10 controls. For each one write what the lab does, the evidence (file, policy or log) and the gap.
  - **Done when:** The table is in `docs/`. It turns lab work into control language.

## G. Azure platform, cost and databases

- [ ] **G1. Orphan finder** · S · free
  - **TL;DR:** Write Resource Graph queries for unattached disks, unused public IPs and empty resource groups. Save them in `scripts/`.
  - **Done when:** One command lists waste.
- [ ] **G2. Azure spend card** · M · free
  - **TL;DR:** A scheduled GitHub Action with a read-only OIDC identity (Reader + Cost Management Reader) queries month-to-date cost by resource group and posts to Discord. Homepage can read the same JSON.
  - **Done when:** The Discord number matches Cost Analysis.
- [ ] **G3. Azure alerts to Discord** · M · $
  - **TL;DR:** Write a short ADR first, because Function apps need storage and `lab-baseline` blocks public storage. A Logic App is the simple option: Action Group > Logic App > Discord webhook, with the webhook in Key Vault.
  - **Done when:** A test alert lands in `#lab-alerts`.
- [ ] **G4. Budget kill switch** · M · free · after G3
  - **TL;DR:** At 100% actual spend, start a job that deletes only resource groups tagged `lifecycle=ephemeral`. Start in dry-run mode. Cost data can lag by up to a day, so this is a backstop, not a brake.
  - **Done when:** The dry run lists the right groups and never a permanent one.
- [ ] **G5. Daily snapshot Workbook** · M · free
  - **TL;DR:** Build an Azure Workbook on Resource Graph: public IPs, untagged resources, policy compliance, recent changes. Export the JSON to Terraform.
  - **Done when:** One page answers "what changed since yesterday?"
- [ ] **G6. Azure Database for PostgreSQL** · M · $$
  - **TL;DR:** Price the smallest burstable size. Deploy it with a private endpoint, dump the Pi database, restore it to Azure, and repoint lab-api. Destroy it afterwards.
  - **Done when:** Row counts match. Good preparation for the PostgreSQL Applied Skill (K7).
- [ ] **G7. Postgres performance basics** · M · free · after Week 8
  - **TL;DR:** Load a few hundred thousand rows, run a slow query, read `EXPLAIN ANALYZE`, add an index and compare.
  - **Done when:** You can read a query plan and explain a sequential scan.
- [ ] **G8. Postgres point-in-time recovery** · L · $
  - **TL;DR:** Turn on WAL archiving to Azure Blob, take a base backup, drop a table on purpose, and recover to one minute before.
  - **Done when:** You have measured your real recovery time and data loss.
- [ ] **G9. Container Apps version of lab-api** · M · $
  - **TL;DR:** Build an amd64 image, deploy it to Azure Container Apps with scale to zero, and compare the effort with AKS.
  - **Done when:** You can say when AKS is overkill.
- [ ] **G10. Terraform modules with real versions** · M · free
  - **TL;DR:** Move `modules/` to its own repo, tag `v1.0.0`, and use a Git source pinned with `?ref=`. Make a breaking change as `v2.0.0`.
  - **Done when:** One environment stays on v1 while another moves to v2.
- [ ] **G11. Azure Verified Modules comparison** · S · free
  - **TL;DR:** Find the verified module for a resource you built by hand, such as the storage account. Compare inputs, defaults and complexity.
  - **Done when:** You have an opinion on "write or adopt" with an example.
- [ ] **G12. Landing zone on paper** · M · free
  - **TL;DR:** Sketch management groups, subscriptions, policy and network for a 5-team organization. Compare it with Microsoft's landing zone reference.
  - **Done when:** You can explain two places where you would differ, and why.

## H. Development and CI/CD

- [ ] **H1. Static checks for Terraform** · M · free · moved to the main plan, Week 6
  - **TL;DR:** Add TFLint and Checkov or Trivy config scanning to `terraform.yml`. Start as warnings, fix or suppress with a reason, then make them block.
  - **Done when:** An open NSG rule fails the PR.
- [ ] **H2. Dependabot or Renovate** · S · free · moved to the main plan, Week 7
  - **TL;DR:** Add a config covering GitHub Actions, Terraform providers, Docker and pip. Group minor updates so you get one PR a week.
  - **Done when:** The first bot PR is merged after CI passes.
- [ ] **H3. Pre-commit hooks** · S · free · moved to the main plan, Week 7
  - **TL;DR:** Add `.pre-commit-config.yaml` with `terraform fmt`, YAML lint and a secret scanner such as gitleaks.
  - **Done when:** A fake token is blocked before it reaches this public repo.
- [ ] **H4. `terraform test`** · M · free
  - **TL;DR:** Write `.tftest.hcl` files for the `tags` and `storage-account` modules using plan-only runs.
  - **Done when:** CI fails if someone turns on public access.
- [ ] **H5. Manifest validation in CI** · S · free
  - **TL;DR:** Run `kubectl kustomize` on each folder, and pipe the output through kubeconform with the cluster's version.
  - **Done when:** A typo in a manifest fails before `apply.sh`.
- [x] **H6. Single source for the lab-api version** · M · free
  - **TL;DR:** The version lives in four places. Keep it in one file, and read it in the workflow and app. Done 2026-12-29 with lab-api 0.1.9, see `docs/lab-api-version-build.md` and ADR 0011. Digests were left out: CI publishes each version once instead.
  - **Done when:** A release changes one line.
- [ ] **H7. Native arm64 builds** · S · free
  - **TL;DR:** Switch the image job to a GitHub arm64 runner and remove QEMU.
  - **Done when:** You have written down the build time before and after.
- [ ] **H8. PowerShell module for the lab** · M · free
  - **TL;DR:** Move the loose functions in `scripts/` into a module with help text, and add three Pester tests.
  - **Done when:** `Get-Help` works and the tests run in CI.
- [ ] **H9. Dev container** · M · free
  - **TL;DR:** Add a `.devcontainer` with Terraform, az, kubectl, Helm and Python pinned.
  - **Done when:** A friend can run the tests with nothing else installed.

## I. Hybrid: Pi and Azure together

- [ ] **I1. Arc-connect the Pi cluster** · M · free
  - **TL;DR:** Check arm64 support for the Arc agents, run `az connectedk8s connect`, and browse the cluster from the portal.
  - **Done when:** The Pi nodes show in Azure Resource Graph.
- [ ] **I2. GitOps with Flux** · L · free, or $ through Arc · moved to the main plan, Week 10
  - **TL;DR:** Start with one app: point Flux at `k8s/sandbox/`, change it by hand, and watch Flux put it back. Run it standalone for free, or as the Arc extension.
  - **Watch out:** Through Arc, GitOps is billed per vCPU after the first 6 free, and three Pi 5s have 12. Check the current rate.
  - **Done when:** You deploy with a merge instead of `apply.sh`.
- [ ] **I3. Azure Policy on the Pi cluster** · M · check price · after I1
  - **TL;DR:** Install the Azure Policy extension, assign the Week 5 AKS initiative in audit mode, and compare compliance for both clusters.
  - **Done when:** One policy reports on AKS and the Pi side by side.
- [ ] **I4. Workload identity from K3s to Azure** · L · free
  - **TL;DR:** Give K3s a service-account issuer URL that Entra can reach, publish the public signing keys there (GitHub Pages works), and create a federated credential. No stored Azure secret remains on the Pi.
  - **Done when:** The triage agent calls Azure with no key. Take an etcd snapshot before changing issuer flags.
- [ ] **I5. Defender for Containers on the Pi cluster** · M · check trial · after I1
  - **TL;DR:** Check arm64 and K3s support first. Enable the trial, connect through Arc, trigger a sample alert, and turn it off the same session.
  - **Done when:** You saw the alert, and the plan is back to Free.
- [ ] **I6. One dashboard for both sides** · M · free
  - **TL;DR:** Add the Azure Monitor data source to the Pi's Grafana with a read-only identity. Put AKS and Pi node health on one page.
  - **Done when:** One screen shows both clusters.
- [ ] **I7. Failover drill** · L · $
  - **TL;DR:** Run lab-api on both the Pi and Azure. Decide how clients find it (DNS or Traffic Manager), stop one side, and time the switch.
  - **Done when:** You have a measured failover time and a list of what did not fail over.
- [ ] **I8. Azure Update Manager for a Pi** · S · check price
  - **TL;DR:** Arc-enable one Pi as a server (check OS and arm64 support) and run an update assessment only.
  - **Done when:** You see missing patches in Azure. Remove the agent if it costs anything.

## J. Dashboards, console and fun

- [x] **J1. Lab Console v1** · L · free
  - **TL;DR:** Build a small web page on lab-api: a read-only board first, then a short allowlist of actions such as restarting a deployment. Take identity from the Tailscale header and log every action. Built 2026-12-23, see `docs/ops/build-1-ops-console.md`.
  - **Done when:** You restart Homepage from your phone, and an unlisted user gets a 403.
- [ ] **J2. Touchscreen wall display** · M · hardware
  - **TL;DR:** Attach a touchscreen to a Pi, run a browser in kiosk mode, and rotate between Homepage and a Grafana kiosk URL.
  - **Done when:** It survives a power cut without a keyboard.
- [ ] **J3. Scenario tile on Homepage** · S · free
  - **TL;DR:** Add a lab-api endpoint that returns only "broken" or "healthy" with no cause. Read it with a `customapi` card.
  - **Done when:** The tile changes during a drill without spoilers.
- [ ] **J4. Discord slash commands** · M · free
  - **TL;DR:** Write a small bot that connects outward, so nothing is exposed. Start with `/status` and `/nodes`, and restrict it to your user ID.
  - **Done when:** `/status` answers from your phone.
- [ ] **J5. Weekly lab recap** · S · free
  - **TL;DR:** A Friday CronJob posts restarts, alerts, the number of commits and the top issue of the week.
  - **Done when:** It gives you a head start on the Friday log.
- [ ] **J6. Drill leaderboard** · S · free · after Week 8
  - **TL;DR:** Store the time from "broken" to "fixed" in Postgres and graph your best time per fault. Add the agent as a second player.
  - **Done when:** You can see whether you are faster than last month.
- [ ] **J7. Raid-night mode** · S · free
  - **TL;DR:** Create a Kuma maintenance window for your play times so only critical alerts reach you.
  - **Done when:** A test warning stays quiet, and a real outage does not.
- [x] **J8. Live map, part 1: overview API** · M · free
  - **TL;DR:** Add `/api/v1/overview` to lab-api: nodes, chosen Deployments, CronJob last-success times, node temperature and disk from Prometheus, and monitors down from Kuma. Use a new `map-reader` ServiceAccount with no access to Jobs or ConfigMaps, so it cannot leak a sandbox answer. The design is in `docs/live-map/design.md`.
  - **Done when:** One `curl` shows a sandbox fault as a symptom, and with Prometheus stopped the endpoint still answers and marks those values "unknown".
- [x] **J9. Live map, part 2: list page** · M · free
  - **TL;DR:** Guide: `docs/live-map/build-2-phone-page.md`. Serve one plain HTML page from the same app: problems first, then every item grouped by area. Publish it with a Tailscale Ingress and link it from Homepage. Keep it read-only, because there is no login. J1 already shows nodes and three services; this one covers the whole lab.
  - **Done when:** It loads in your browser over Tailscale and a drained node shows up within a minute.
- [x] **J10. Live map, part 3: the isometric map** · L · free
  - **TL;DR:** Guide: `docs/live-map/build-3-isometric-map.md`. Draw the same data as SVG blocks on four areas: home, Azure core, Azure ephemeral, outside. Place blocks automatically in a grid. Read planned items and connection lines from `map.yaml`, and draw planned items as grey outlines.
  - **Done when:** A new Deployment appears without editing the page, and Week 6 to 8 items show as outlines.
- [ ] **J11. Live map, part 4: Azure discovery** · M · free · after I4
  - **TL;DR:** Query Azure Resource Graph once a minute, cache it, and sort by the `lifecycle` tag. Use its own Entra app with Reader on the subscription, assigned in `lab-core`. ADR 0006 names a second Pi app as the reason to move to federation, so do I4 first or write down why not. Known on 2026-12-29: one storage account has no `lifecycle` tag, so it will show as unsorted.
  - **Done when:** A `terraform apply` fills in the ephemeral area by itself, the nightly destroy turns it back to outlines, and a failed sign-in shows "unknown" instead of "off".
- [ ] **J12. Live map, part 5: alert replay** · M · free · after Week 8
  - **TL;DR:** Read the last triage run from Postgres and light up its path: Kuma, agent, Foundry, Discord. Respect the browser's reduced-motion setting.
  - **Done when:** You can replay the last real alert, and the cause stays hidden until the drill is solved.
- [ ] **J13. Maintenance mode** · L · free · after J9 and Week 6
  - **TL;DR:** Start and End buttons on the ops console. A window has a scope (one node or the whole lab), a reason and an end time, and it ends by itself. Alerts are labelled and quiet while it runs, and the live map shows it. Decide first: pause each tool, or send Kuma and Grafana through one relay that knows about the window.
  - **Done when:** A planned reboot stays quiet, an unplanned failure on another node still alerts, and a forgotten window closes on its own.
- [x] **J14. Live map, part 4: version 2** · L · free
  - **TL;DR:** Guide: `docs/live-map/build-4-map-v2.md`. Apps on the node they run on, an info box, a bar with the state of the lab, a Nodes page, and a link to Ops.
  - **Done when:** An app that moves to another node moves on the map.
- [ ] **J15. Live map: Jobs, Connections and Azure pages** · L · free · after J14, Azure after J11
  - **TL;DR:** Guide: `docs/live-map/build-5-pages.md`. The three pages from the canvas mockup. Jobs shows seven days for each CronJob, and first needs a check that Prometheus keeps that history. Connections draws each path in `map.yaml` as its own row. Azure shows cost and session state once J11 can sign in.
  - **Done when:** Jobs, Connections and Azure each have a page.
- [ ] **J16. Ops console, version 2** · L · free · after J14
  - **TL;DR:** Guide: `docs/ops/build-2-more-actions.md`. See and do more: restart seven apps, show recent events and logs of one app, cordon a node, start a job by hand. Draining stays in the terminal. Same colors as the map. Each action has a narrow permission and an audit line.
  - **Done when:** You fix a real problem from the map without opening a terminal.

## K. Architecture practice and credentials

- [ ] **K1. Well-Architected review of the lab** · M · free
  - **TL;DR:** Go through the five pillars. Write one strength, one risk and one next step for each.
  - **Done when:** It fits on one page and each risk has an ID from this list.
- [ ] **K2. One system, three audiences** · M · free
  - **TL;DR:** Explain the lab in one paragraph for an executive, one diagram for engineers and one table for security.
  - **Done when:** Someone non-technical can tell you back what it does.
- [ ] **K3. Architecture kata** · S · free
  - **TL;DR:** Set a 30-minute timer and design from a short brief, such as "a disconnected site needs AI search over 1 TB of documents". Write the options, your decision and what would change your mind. Get it critiqued.
  - **Done when:** You have done three and can see what you keep missing.
- [ ] **K4. Reverse an ADR** · S · free
  - **TL;DR:** Take ADR 0003, 0004 or 0005 and argue for the option you rejected, as strongly as you can.
  - **Done when:** You either feel more sure or have changed your mind.
- [ ] **K5. Tabletop incident** · S · free
  - **TL;DR:** Pick an event such as "the CI identity was stolen". Write the first hour: detect, contain, communicate, recover. Check that the logs you need actually exist.
  - **Done when:** At least one gap became a new item here.
- [ ] **K6. Applied Skill: Defender for Cloud regulatory compliance** · M · free
  - **TL;DR:** Do the linked Learn path, then take the lab assessment in Microsoft's sandbox (about 2 hours).
  - **Done when:** It is on your transcript.
- [ ] **K7. Applied Skill: Azure Database for PostgreSQL** · M · free
  - **TL;DR:** Best after the Week 8 Postgres build or G6. Same sandbox format.
  - **Done when:** It is on your transcript.
- [ ] **K8. Write one public post** · M · free
  - **TL;DR:** Good candidates: the IP-forwarding bug where the capture looked perfect, or how the agent scored. Lab only, nothing from any employer.
  - **Done when:** It is published, or a friend has read it.
- [ ] **K9. Terraform Associate** · L · exam fee
  - **TL;DR:** You already use it daily. Take a practice exam first. Only study if it shows gaps.
  - **Done when:** You have decided yes or no from a score, not a feeling.

---

## Add your own

Copy this block into the right section and use the next free number:

```markdown
- [ ] **X0. Name** · S/M/L · free/$/$$
  - **TL;DR:** Two or three sentences on how.
  - **Done when:** One thing you can check.
```

## Dropped

Ideas I decided against, with the reason, so they don't come back:

- Pi-hole or AdGuard: DNS trouble before, and little carry-over.
- A second up/down monitoring tool: Kuma and Healthchecks already cover it.
