# Learning log

How this works:
- The plan for each week lives in `docs/week-NN.md`. Claude writes and replaces those.
- Your log for each week lives in `docs/learning/learning-week-NN.md`. Say "done for today", answer three questions from memory, and Claude saves your answers there in your own words.
- This file holds only what spans weeks: the index, the benchmarks, the commands cheat sheet, and the "at work I would check first" list.
- Claude starts each week's log from `docs/learning/_template.md` and keeps this index and the commands list current, in one PR a week.

## Index

- [Week 0 (Nov 13-15 2026): Pi lab](docs/learning/learning-week-00.md)
- [Week 1 (Nov 16 2026): Azure foundation](docs/learning/learning-week-01.md)
- [Week 2 (Nov 23 2026): Azure Policy as Code](docs/learning/learning-week-02.md)
- [Week 3 (Nov 30 2026): Private Link and private DNS](docs/learning/learning-week-03.md)
- [Week 4 (Dec 7 2026): F5 ingress, hub NVA, private AKS, Prometheus + Grafana](docs/learning/learning-week-04.md)
- [Week 5 (Dec 22 2026): AKS policy, private Key Vault, triage agent v0, ops console, live map, one-line releases](docs/learning/learning-week-05.md)
- Side quests: [Homepage](docs/learning/side-quest-homepage.md), [dashboard, Tailscale operator and Headlamp](docs/learning/side-quest-dashboard-tailscale-headlamp.md)
  
## Benchmarks (Week 0)

Run `bash ~/pi/scripts/etcd-fsync-test.sh` on each node. Target: 99th percentile fdatasync under 10,000 usec (10 ms).

| Node | Drive | USB link (`lsusb -t`) | fsync p99 (usec) | Notes |
|---|---|---|---|---|
| pi-node1 | 1000MB/s SanDisk | | 628 | |
| pi-node2 | 600MB/s SanDisk | | 498 | |
| pi-node3 | 600MB/s SanDisk | | 627 | |

- A new etcd member joins as a learner and is promoted automatically (journalctl -u k3s | grep -iE "learner|promot"). Check /readyz?verbose for [+]etcd ok.
- K3s's bundled kubectl is the k3s binary and always reads /etc/rancher/k3s/config.yaml, which is why it prints permission warnings as a non-root user. A standalone upstream kubectl in ~/.local/bin avoids them without loosening file permissions.
- Before rejoining a rebuilt node: delete the old Node object and any leftover node-password Secret, pin K3S_VERSION to match the running servers, and take an etcd snapshot first.
  
## Commands I keep looking up

- `k get endpointslices -l kubernetes.io/service-name=web`: the pod IPs behind a Service.
- `k describe node <node>`: read Conditions and Events when a node drops (for example "Kubelet stopped posting node status").
- `kubectl apply -k .`: apply a Kustomize directory. Use `-k`, not `-f`, wherever a `kustomization.yaml` exists.
- `kubectl kustomize k8s/<app>`: print the finished YAML without applying it. Good for checking which image tag comes out.
- `kubectl get deploy,cronjob -A -o wide | grep lab-api`: which version every lab-api workload runs.
- `kubectl create job --from=cronjob/<name> <job-name>`: run a CronJob now to test it.
- `kubectl auth can-i <verb> <resource> --as=system:serviceaccount:<ns>:<name>`: test RBAC as a ServiceAccount.
- `kubectl auth can-i patch deployment/<name> -n <ns> --as=...`: the same test for one named object, for Roles that use `resourceNames`.
- `kubectl -n <ns> get pods -w`: watch a restart happen. RollingUpdate starts the new pod first, Recreate stops the old one first.
- `kubectl get deploy -A`: exact Deployment names and namespaces, before writing RBAC for them.
- `kubectl get ingressclass -o wide`: which controller owns each Ingress class.
- `curl -H "Host: <name>" http://<ip>/`: test an Ingress before touching DNS.
- `helm list -A`: every Helm release in every namespace.
- `ssh -t <host> 'sudo ...'`: the `-t` is needed when sudo asks for a terminal.
- `& $HOME\venvs\lab-api\Scripts\Activate.ps1`, then `cd lab-api` and `python preview.py`: the live map on my PC with made-up data, at `http://localhost:8000`.
- `gh pr create --fill`: open a PR from the current branch, taking the title and body from your commit message.
- `gh pr checks --watch`: follow the PR's CI checks until they finish.

## At work I would check first (daily Azure snapshot, about 15 minutes)

**Is anything broken or about to be?**
- Service Health, then Health history and Planned maintenance: Azure-side incidents touching my regions or services.
- Monitor, then Alerts: alerts fired in the last 24h, any still unacknowledged.
- Activity log failures: `az monitor activity-log list --offset 1d --query "[?status.value=='Failed']" -o table`
- Backup center, then Jobs: any failed backup. Update Manager: machines with pending critical patches.
- NVA or firewall in a hub: is IP forwarding enabled on its NIC, and does the UDR next hop point at an address something actually answers on? (Next hop says where traffic is sent, not whether it is forwarded.)

**Did the security posture change?**
- Defender for Cloud: secure score trend and new high-severity recommendations.
- Azure Policy compliance: `az policy state summarize`. Look for a drop in compliant resources, not the absolute number.
- Entra: sign-in failures, risky users (ID Protection), PIM activations, and new role assignments (Activity log, `Microsoft.Authorization/roleAssignments/write`).
- Expiring credentials: Key Vault secrets and certs near expiry, and app registration secrets (Entra, App registrations).

**Did the shape of the environment change?**
- Resource Graph, public IPs: `az graph query -q "resources | where type =~ 'microsoft.network/publicipaddresses' | project name, resourceGroup, ip=properties.ipAddress"` (needs `az extension add --name resource-graph`).
- Resource Graph, untagged resources and resources outside allowed regions.
- NSGs allowing inbound from Any or 0.0.0.0/0. Gateway and tunnel status for VPN or ExpressRoute.
- Azure Advisor: `az advisor recommendation list --category Security`, then Reliability.

**Is money behaving?**
- Cost analysis: yesterday vs the 7-day average, and cost anomalies. Budget alerts at risk.
- At work, I want to create a dashboard or something in Azure that would be helpful to give something like a snapshot of the environment. Though I don't know what that really looks like. Maybe I need help creating a list of things I should check first in an Azure environment each day to get more familiar.