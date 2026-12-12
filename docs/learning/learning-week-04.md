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
- Rejoined pi-node1: imaged the new SSD (same hostname and MAC, so the dnsmasq reservation held), node-prep.sh, health.sh, then etcd-fsync-test.sh gated the join (p99 277 usec against a 10,000 usec limit). Joined with `k3s-server.sh join 10.50.0.11 10.50.0.12` and K3S_VERSION pinned to the running v1.37.2+k3s1.
- A new etcd member joins as a learner and is promoted automatically. I confirmed it in `journalctl -u k3s | grep -iE "learner|promot"` and `/readyz?verbose` showing `[+]etcd ok`.
- Before rejoining a rebuilt node: delete the stale Node object and any leftover node-password Secret, pin the K3s version to match the servers, and take an `etcd-snapshot save` first.
- K3s's bundled kubectl is the k3s binary and reads the root-only /etc/rancher/k3s/config.yaml, which is why it printed three permission warnings. A standalone upstream kubectl in ~/.local/bin fixes it without loosening file permissions (that file holds the cluster token).
- Built a hub NVA (`vm-hub-nva`, 10.60.1.4) in `lab-ephemeral` so the `rt-spoke1` default route finally has a next hop. It needs three things: NIC IP forwarding in Azure, `net.ipv4.ip_forward=1` in Linux, and an iptables MASQUERADE rule for the spoke subnet.
- Debugged why the spoke could not reach the internet through it. I had left `ip_forwarding_enabled = true` out of the module call, because I typed the Terraform instead of pasting it. The NVA's own `curl` worked, since its source address is its own, but replies to the spoke carry a foreign source (1.1.1.1), which Azure drops at the NIC unless forwarding is on.
- A packet capture on the NVA looked perfect (SYN in, NAT'd, reply received, reply forwarded), and the spoke still never got the reply. The OS can look healthy while Azure drops the packet at the NIC. Check the NIC flag before the OS.
- NSGs are evaluated at the VM's NIC against the original destination, independent of the UDR next hop. I suspected the spoke NSG, and ruled it out with a temporary allow rule and `list-effective-nsg`. I also confirmed the spoke SYN got out, so there was no outbound block.
- Ruling things out in order worked: next hop (`show-next-hop`), then ping to the NVA, then the NVA's sysctl and NAT counters, then `tcpdump`, then guest counters (`iptables` rules with no target) to prove the packet never reached the guest.
- Rebuilt `lab-digest` as a Discord embed: color by severity (green all clear, amber for pod problems, red for a missing or NotReady node), pod states, a healthy/total table by namespace, and restart counts. The formatting lives in pure functions in `summary.py`, so the unit tests need only the standard library.
- Added `DRY=1` to `app/digest.py`. It prints the embed JSON without posting, so I can check the layout before a real send.
- Moved the digest onto its Kuma Push monitor (`lab_digest` key in the `kuma-push` Secret). The job pushes `up` after Discord accepts the post, and `down` if the post or the cluster query fails. A degraded cluster is not a digest failure, because Kuma's other monitors cover that.
- Mistake: I pasted a block one indent level too deep, so `restarting` was only defined inside a `for` loop. The tests caught it only in the empty-pod cases, which is a good reason to write edge-case tests.
- Discord limits to remember: embed field values max out at 1024 characters, and the default Python `User-Agent` gets a 403 from Discord's edge.
- Private DNS zone links are named resources. My break-it command used `link-spoke1`, but Terraform calls it `link-aks-spoke1`, so the delete hit nothing and `terraform plan` correctly said "no changes". Check the real names with `az network private-dns link vnet list` before a break drill.
- `terraform plan` showed `upgrade_settings` and `tags = {}` drifting on the AKS `default_node_pool`. Azure fills in defaults (10% surge, 0 drain, 0 soak) that the config does not declare. Declaring them, and tagging the pool with `module.tags.tags`, makes the plan clean.
- A scaled-to-zero target does not show `up == 0`. Service discovery drops it, so an exporter-gone alert has to use `absent()`.
- The Homepage Grafana widget reads server stats, and Grafana limits those to a server admin. An org Admin, Editor or Viewer, and a service account, cannot do it. I accepted the Grafana Admin flag on a dedicated `homepage` user as a lab trade-off.
- Tailscale Ingress gives HTTPS and needs no DNS record, so Grafana is tailnet-only, with `kubectl port-forward` as the fallback.

## Commands I looked up twice

- `kubectl apply -k k8s/sandbox/` (apply the kustomization, not `-f`)
- `kubectl -n sandbox create job r-$(date +%s) --from=cronjob/scenario-run` (a fresh job name every time, because old Job names stick around)
- `kubectl -n sandbox delete jobs --all` (clear failed or stuck jobs after fixing a mount)
- `kubectl -n sandbox logs job/<name>` (look for "NOT POSTED" when no webhook is set)
- `kubectl -n sandbox get secret scenario-player-token -o jsonpath='{.data.token}' | base64 -d` (print the token for Headlamp)
- - `sudo k3s etcd-snapshot save --name <name>` then `sudo k3s etcd-snapshot ls` (snapshot before any etcd membership change)
- `kubectl get --raw='/readyz?verbose' | grep -i etcd` (quick etcd health from the API)
- helm template <release> <chart> --version <v> -f values.yaml | grep -n -E '<keys>': check that your values landed before you install.
- `az vm run-command invoke -g <rg> -n <vm> --command-id RunShellScript --scripts "<cmd>"` (run commands on a VM with no public IP and no SSH path; works through the Azure agent, ignores UDRs and NSGs)
- `az network watcher show-next-hop -g <rg> --vm <vm> --source-ip <ip> --dest-ip <ip> -o table` (what route Azure picks for a destination)
- `az network watcher test-ip-flow ... --direction Inbound|Outbound` (which NSG rule would match; stateless)
- `az network nic show-effective-route-table -g <rg> -n <nic> -o table` and `az network nic list-effective-nsg -g <rg> -n <nic>` (what Azure actually applies to the NIC)
- `az network nic show ... --query "{fwd:enableIPForwarding}"` (the property name is case-sensitive: `enableIPForwarding`; the wrong casing returns a blank, not an error)
- `az network private-dns link vnet list -g rg-lab-core-net -z privatelink.eastus.azmk8s.io --query "[].name" -o tsv`
- `helm show chart oci://ghcr.io/prometheus-community/charts/prometheus | grep -E '^(version|appVersion):'` (same for the Grafana chart)
- `kubectl -n monitoring port-forward svc/prometheus-server 9090:80`


## Kubernetes this week

- `command` vs `args`: when a container has both, `command` is the executable and `args` are passed to it. To run a script block from `args`, use `command: ["sh", "-c"]`. Without it, the args block never runs (the wow-nudge bug).
- Kustomize `configMapGenerator` must be declared in `kustomization.yaml`. If it's missing, pods sit in `ContainerCreating` with a `FailedMount` event, and Jobs that already failed keep their old names.
- A new CronJob file also has to be listed under `resources:` in `kustomization.yaml`, or `kubectl` returns NotFound. (I missed this today.)
- Secrets are read when a pod starts. After creating or rotating one, test with a fresh Job. A missing optional Secret fails silently, so log when it's skipped.
- A rolling update with a broken new pod leaves the old pods serving. It looks like a stuck rollout, not an outage.
- Headlamp: Spawn Job runs a CronJob once, and a `headlamp-admin-token` Secret gives a permanent admin login.
- K3s etcd status: node1 rejoined on 2026-12-05 (replacement SSD). 3 nodes Ready, 3 etcd members, so one node can reboot without losing the API. Still reboot one at a time and wait for Ready between each.
- F5 NGINX Ingress Controller (chart 2.9.1, controller 5.8.1) now runs beside Traefik. It uses the f5 IngressClass, which is not the default, and a NodePort Service on 30080/30443. Traefik keeps 80/443, and the cluster now has three classes (traefik, tailscale, f5).
controller.watchNamespaceLabel is what scopes F5 to namespaces labeled ingress-controller=f5. Removing the label made F5 return 404 for that host, and putting it back fixed it.
- A class-less Ingress is not private to one controller. Traefik claims it because it's the default class, and F5 also processes it, so two controllers served one Ingress. Always set ingressClassName, which is the Week 5 break drill.
- Helm silently ignores value keys it doesn't know. helm template | grep before the install proved each key landed (class name, args, NodePorts, image tag).
- In bash, a variable is V=2.9.1. set V=... is cmd syntax and sets nothing.
- Prometheus chart 31.1.0 and Grafana chart 15.0.0 in namespace `monitoring`: 60 s scrape, 7 d or 8 GB retention, `local-path` PVCs (pinned to one node, not durable), Grafana at `https://grafana.tail1e129f.ts.net`. Imported dashboards 1860 and 15757.
  
## Azure study notes (AZ-700 / SC-500)

- Defender for Cloud: foundational CSPM is free, and each paid plan has a 30-day trial. Plan to learn the free tier and watch costs before enabling any paid plan.
- Applied Skills: Defender for Cloud regulatory compliance controls is the better fit for SC-500. PostgreSQL goes before Week 10 (weekend hour or a spare Thursday).
- Daily "at work I would check first" list (12 items), now in LEARNING.md: service health, alerts, activity log failures, backup/update status, Defender secure score, Policy compliance, Entra sign-ins/PIM/role assignments, expiring credentials, Resource Graph for public IPs and untagged resources, NSG rules allowing Any inbound, Advisor, cost anomalies.
- Week 4 plan written (`docs/week-04.md`): F5 NGINX Ingress beside Traefik, AZ-700 core networking, SC-500 identity plus a private AKS in Terraform, Prometheus + Grafana (needs node1 back).
- `rt-spoke1` has a single route, `default-via-hub-nva` (0.0.0.0/0 to NVA 10.60.1.4), on `snet-spoke1-app`. For the Tuesday break drill, change this route's next hop and don't add a duplicate.
- a path can look healthy in the capture (SYN in, NAT'd, reply forwarded) while Azure silently drops the packets at the NIC. Check the NIC flag before the OS

## Questions I still have

- Does this K3s enforce NetworkPolicy? I haven't tested it yet. The `deny-all-netpol` scenario will be the first test, and it will report "no effect" if enforcement is off.
- I haven't run a full random scenario start to finish (inject, diagnose, fix, "Sandbox fixed"). Only reset is confirmed.
- When should the lab-digest Kuma monitor go live? It waits for lab-api 0.1.3.
- - The fsync test showed p99.9 spikes of 68-85 ms on node1 while it was still settling after the join. Do they go away when the node is idle? (Re-run the test and count `request stats` warnings in the k3s journal.)
- I rebooted node3 to test fault tolerance, but it came back too fast to see NotReady. Redo it with `kubectl get nodes -w` running in a second session to see the API stay up.
- What does Prometheus actually use in memory over a few days? The 150 to 400 Mi figure was an estimate.
- Can GitHub Actions reach a private AKS cluster only through an in-network runner, or does `az aks command invoke` work with local accounts disabled?

## Next week

- Mon: F5 NGINX Ingress via Helm (NodePort, own IngressClass). Confirm the chart version with `helm show chart` first.
- Tue: AZ-700 core networking and ADR 0004 (no Azure Firewall this week). Break drill on the `rt-spoke1` route.
- Wed: SC-500 identity and the private AKS Terraform in `terraform/envs/lab-ephemeral`.
- Thu: Prometheus + Grafana in `monitoring`.
- Fri: integration and cost watch.
- Overflow: Lab API 0.1.3 (/metrics, WoW M+ gauges, app.main import test, Kuma ping in digest).