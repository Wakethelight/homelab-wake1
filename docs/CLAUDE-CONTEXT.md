# Homelab context (update after each session)

## Ground rules (decided 2026-12-03)
- Dedicated lab email: wakemylight@gmail.com (budget alerts, Healthchecks, GitHub notification routing for this repo). Keep the main email on budget alerts only, if wanted.
- Azure monthly budget: $150 (was $50). Change is in terraform/envs/guardrails/variables.tf (CI uses the default), repo variable BUDGET_ALERT_EMAILS, and ADR 0002 (thresholds scaled 3x: about $15 per permanent resource, about $30 total permanent idle). Branch lab/budget-150. Verify with `az consumption budget list`. The nightly destroy stays; the bigger budget buys longer sessions, not always-on AKS.
- Monitoring stance: three tools, three jobs. Kuma = up/down from inside. Healthchecks.io = outside dead-man switch. Discord #lab-alerts + Homepage = the one inbox and front page. New things must feed those, or be something I would build at work. Grafana (Week 9, via Helm) is the only planned addition. Pi-hole/AdGuard skipped for now.
- Goals: learn development (Python, containers, CI), grow cloud-centric Azure architect skills, build an on-prem + cloud ecosystem I can show at work. Everything should map to Azure and Kubernetes work.
- How I want files delivered: inline, in small pieces with a line on what each part does, so I type or paste them myself. Not a zip.

## Build order for the ideas (agreed 2026-12-03)
1. DONE (2026-12-03): Lab API v0, lab-digest rewritten in Python, containerized (arm64), built in GitHub Actions, Homepage card live. See the lab-api bullet under Cluster workloads.
2. Azure spend card: scheduled GitHub Action, new read-only OIDC identity (Reader + Cost Management Reader), posts month-to-date spend by resource group to Discord and Homepage.
3. Azure alerts to Discord + budget kill switch: Action Group to a Python function (or Logic App) posting to #lab-alerts; at 100% actual it deletes lifecycle=ephemeral groups. Wrinkle: Function apps need a storage account and lab-baseline forbids public access on storage. Options: exemption with expiry, Logic App (no storage account), or VNet integration + private endpoints (hourly cost, higher Function tier). Write an ADR. Later: more functions behind "action" buttons.
4. Arc + Flux GitOps on the Pi cluster, after node1 is replaced (etcd has no fault tolerance). Check Arc extension pricing and Pi memory first.
5. Scenario generator (CronJob breaks things in a sandbox namespace, Discord posts the symptom, a check script posts when fixed). Whenever for fun.

## Hardware and network
- pi-gw (Pi 4): 10.50.0.1. dnsmasq (DHCP + DNS for lab.internal), nftables, Tailscale subnet router.
- pi-node1/2/3 (Pi 5): 10.50.0.11/12/13. K3s servers (control-plane + etcd), USB SSD boot.
- pi-node1 is DOWN (SSD failure). Replacement drive pending. etcd has 2 members and ZERO fault tolerance: never reboot node2 and node3 at the same time. Rebooting either one alone also takes the API down until it returns.
- Access: Tailscale (phone + PC). Split DNS sends *.lab.internal to 10.50.0.1. CoreDNS forwards lab.internal to pi-gw via the coredns-custom ConfigMap.

## Cluster workloads (repo: k8s/<name>/ with apply.sh)
- pulse namespace: lab-pulse + lab-digest CronJobs (Discord #lab-pulse); wow-weekly + wow-nudge CronJobs (Raider.IO to a separate Discord channel, embeds). Secrets via create-secrets.sh. wow-weekly also pushes up/down to the Kuma Push monitor "wow-weekly job" (8-day interval) through the optional Secret wow-kuma-push (k8s/wow/create-kuma-push-secret.sh).
- lab-api (k8s/pulse/lab-api.yaml, source in lab-api/): FastAPI image ghcr.io/wakethelight/lab-api, currently 0.1.2 (public GHCR package, arm64, built by .github/workflows/lab-api.yml on merge to main; mutable version tag plus an immutable sha-<commit> tag). Deployment + Service lab-api.pulse.svc:8080 (ClusterIP, no ingress, no auth) serving /healthz, /api/v1/status and /api/v1/nodes. The lab-digest CronJob runs the same image (python -m app.digest). Reuses ServiceAccount pulse-reader (get/list on nodes and pods) and ConfigMap lab-digest (EXPECTED, DASHBOARD_URL); webhook in Secret lab-pulse. digest.sh and the lab-digest-script ConfigMap are retired (git rm digest.sh once verified). Release rule: bump the version in the workflow VERSION, lab-api.yaml, digest.yaml and main.py together, because IfNotPresent plus a mutable tag keeps the cached image on the nodes.
- watchdog (k8s/watchdog/, pulse namespace): healthchecks-ping CronJob every 5 min. Check 1 (cluster heartbeat) is pinged on every run. Check 2 (Kuma answers HTTP) is pinged only when Kuma's Service responds. Both checks use Period 5 min and Grace 10 min, so an alert lands about 15 min after the last good ping. Secret healthchecks-ping (keys url, kuma_url) via create-secrets.sh; Enter keeps a stored value. Image curlimages/curl:8.10.1 (newer tags exist; arm64 for 8.23.0 was not verified).
- kuma: Uptime Kuma 2.x (PVC, Traefik ingress kuma.lab.internal), status pages lab/apps/gw, alerts to #lab-alerts.
- homepage: Wake Lab dashboard (kustomize; config files in k8s/homepage/config/), Kuma widgets, Raider.IO customapi cards, a Lab API customapi card (reads lab-api /api/v1/status; deployed), home.lab.internal + Tailscale hostname.
- headlamp: Kubernetes console over Tailscale.
- Tailscale operator in the tailscale namespace.

## Repo layout
- terraform/{envs/guardrails,envs/lab-core,envs/lab-ephemeral,modules/}; state in storage account stlabtfstate19140 (rg-lab-tfstate, container tfstate), one key per env; local backend.hcl and terraform.tfvars are git-ignored.
- pi/ (gateway config, node scripts), k8s/, lab-api/ (Python app, Dockerfile, tests), docs/week-NN.md, LEARNING.md, ROADMAP.md, scripts/New-LabIssues.ps1.
- GitHub Actions: Terraform workflows run on terraform/** changes; lab-api.yml runs tests on PRs and builds and pushes the image on main for lab-api/** changes.
- Repo visibility: the repo turned out to be PUBLIC on 2026-12-03 (anonymous clone worked), was set private briefly, then deliberately made public again after I scanned the full history for secrets and work references (clean) and removed k8s/homepage/config.yaml.bak. It must stay free of secrets: webhooks, tokens and the K3s token go in Kubernetes Secrets only. Public repo means free Actions minutes and free native arm64 runners (ubuntu-24.04-arm is an option for the lab-api build). The GHCR package lab-api is public so the nodes pull without an imagePullSecret. The state account name is visible in the repo, so ADR 0003 leans on Entra-only auth.
- The CI identity (GitHub OIDC) is Contributor on the whole subscription; splitting plan (read-only) from apply is an open loose end that the spend card (idea 2) starts to close.

## Where I am
- Week 3 (Private Link and private DNS), ahead of schedule. Parts A-F done (storage account behind a private endpoint, private DNS zone, proved from the spoke VM).
- ADR 0003 (state account network access): my decision is Option A, extend the exemption (expires 2027-03-01 in terraform/envs/guardrails/policy-exemptions.tf). Review notes applied or to apply: Option B, not C, is the most secure; storage firewalls have no service tags and cap at 400 IP rules, so C does not fit GitHub-hosted runners; set Status to accepted and fix the date; verify with `az storage account show` that shared key access is off. No change to the state account itself.
- Week 3 core still open: blank LEARNING.md sections (Kubernetes this week, At work I would check first, Fri time; doing these 2026-12-04), Friday cleanup checks E.1-E.3.
- Overflow done: outside-the-cluster watcher (Healthchecks.io, two checks), tested by suspending the CronJob and by scaling Kuma to 0. Lab API v0 done.
- Week 4 starts Mon Dec 7: private AKS in Terraform. The ideas above are overflow and must not push core out.

## Open items
- CI gap: tests only import summary.py, so a broken main.py passes CI. Add a test that imports app.main, or run `python -m py_compile` locally.
- Kuma Push monitors for the other CronJobs (wow-nudge, lab-pulse, lab-digest). wow-weekly is done.
- Possible upgrade: a Kuma HTTP monitor that calls the Kuma check's ping URL, to prove Kuma's scheduler runs.
- Node exporter + Prometheus + Grafana (Weeks 6-9 via Helm).
- Ops API / Lab Console (FastAPI, allowlisted actions, Tailscale identity header): Lab API v0 is its first slice.
- Replace pi-node1's SSD and rejoin it as a K3s server; back up the Kuma PVC (Week 14 restic).
