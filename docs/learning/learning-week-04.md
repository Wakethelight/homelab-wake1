## Learned
- Built a `sandbox` namespace for break/fix practice: a 2-replica `web` Deployment (`ghcr.io/wakethelight/lab-api:0.1.2`) with /healthz probes, a Service, and a ConfigMap mounted at /etc/web-config. It is isolated from the real lab workloads.
- Scenario engine (`k8s/sandbox/scenarios.sh`) with 4 modes: `run`, `check`, `reveal`, `reset`. `run` picks a random scenario (never the same one twice in a row) from 8: bad-image, bad-selector, bad-targetport, bad-readiness, oom-limit, missing-configmap, deny-all-netpol, scaled-to-zero.
- Health check = ready/updated/available/replicas all equal 2, observedGeneration current, and /healthz answers. Two healthy checks in a row means "fixed", then it posts "Sandbox fixed" to Discord.
- Identities and RBAC: `scenario-player` (my identity, ClusterRole `edit` bound in sandbox only, plus read-only namespace/node lookup) and `scenario-runner` (used by the CronJobs, Role limited to sandbox). Neither can touch the rest of the cluster.
- Permanent tokens come from a `kubernetes.io/service-account-token` Secret. It never expires, so scope it tightly.
- Triggered from Headlamp with Spawn Job on the suspended CronJobs (scenario-run / reveal / reset). The scenario-reset run worked. `scenario-check` runs every 2 minutes on its own.
- Refactored Kuma push into one Secret, `kuma-push`, in `pulse` (keys: wow_weekly, wow_nudge, lab_pulse, lab_digest). Each job reads its own key into `KUMA_PUSH_URL`, and the URL points at the in-cluster Kuma service.
- Fixed wow-nudge so it actually pushes, and added Kuma push to lab-pulse. Both monitors now show Up.
- Decisions: Bitwarden (free) for lab passwords with a link on Homepage (`services.yaml`). Vaultwarden is deferred until after Week 14 backups. Azure Key Vault is for workload secrets in Week 5.

## Commands I looked up twice
- `kubectl apply -k k8s/sandbox/` (apply the kustomization, not `-f`)
- `kubectl -n sandbox create job r-$(date +%s) --from=cronjob/scenario-run` (a fresh job name every time, because old Job names stick around)
- `kubectl -n sandbox delete jobs --all` (clear failed or stuck jobs after fixing a mount)
- `kubectl -n sandbox logs job/<name>` (look for "NOT POSTED" when no webhook is set)
- `kubectl -n sandbox get secret scenario-player-token -o jsonpath='{.data.token}' | base64 -d` (print the token for Headlamp)

## Kubernetes this week
- `command` vs `args`: when a container has both, `command` is the executable and `args` are passed to it. To run a script block from `args`, use `command: ["sh", "-c"]`. Without it, the args block never runs (the wow-nudge bug).
- Kustomize `configMapGenerator` must be declared in `kustomization.yaml`. If it's missing, pods sit in `ContainerCreating` with a `FailedMount` event, and Jobs that already failed keep their old names.
- A new CronJob file also has to be listed under `resources:` in `kustomization.yaml`, or `kubectl` returns NotFound. (I missed this today.)
- Secrets are read when a pod starts. After creating or rotating one, test with a fresh Job. A missing optional Secret fails silently, so log when it's skipped.
- A rolling update with a broken new pod leaves the old pods serving. It looks like a stuck rollout, not an outage.
- Headlamp: Spawn Job runs a CronJob once, and a `headlamp-admin-token` Secret gives a permanent admin login.
- K3s etcd status: node1 is down (SSD failure), so there are only 2 etcd members and zero fault tolerance. Never reboot node2 and node3 together.

## Azure study notes (AZ-700 / SC-500)
- Defender for Cloud: foundational CSPM is free, and each paid plan has a 30-day trial. Plan to learn the free tier and watch costs before enabling any paid plan.
- Applied Skills: Defender for Cloud regulatory compliance controls is the better fit for SC-500. PostgreSQL goes before Week 10 (weekend hour or a spare Thursday).
- Daily "at work I would check first" list (12 items), now in LEARNING.md: service health, alerts, activity log failures, backup/update status, Defender secure score, Policy compliance, Entra sign-ins/PIM/role assignments, expiring credentials, Resource Graph for public IPs and untagged resources, NSG rules allowing Any inbound, Advisor, cost anomalies.
- Week 4 plan written (`docs/week-04.md`): F5 NGINX Ingress beside Traefik, AZ-700 core networking, SC-500 identity plus a private AKS in Terraform, Prometheus + Grafana (needs node1 back).
- `rt-spoke1` has a single route, `default-via-hub-nva` (0.0.0.0/0 to NVA 10.60.1.4), on `snet-spoke1-app`. For the Tuesday break drill, change this route's next hop and don't add a duplicate.

## Questions I still have
- Does this K3s enforce NetworkPolicy? I haven't tested it yet. The `deny-all-netpol` scenario will be the first test, and it will report "no effect" if enforcement is off.
- I haven't run a full random scenario start to finish (inject, diagnose, fix, "Sandbox fixed"). Only reset is confirmed.
- When should the lab-digest Kuma monitor go live? It waits for lab-api 0.1.3.

## Next week
- Mon: F5 NGINX Ingress via Helm (NodePort, own IngressClass). Confirm the chart version with `helm show chart` first.
- Tue: AZ-700 core networking and ADR 0004 (no Azure Firewall this week). Break drill on the `rt-spoke1` route.
- Wed: SC-500 identity and the private AKS Terraform in `terraform/envs/lab-ephemeral`.
- Thu: Prometheus + Grafana in `monitoring` (needs node1 rejoined).
- Fri: integration and cost watch.
- When the replacement SSD arrives: rejoin node1 to K3s and expect 3 nodes Ready and 3 etcd members.
- Overflow: Lab API 0.1.3 (/metrics, WoW M+ gauges, app.main import test, Kuma ping in digest).