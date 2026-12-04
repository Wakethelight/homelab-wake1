# Week 4 (2026-12-07 to 2026-12-11): Private AKS, F5 NGINX ingress, Prometheus + Grafana

Time: 1 hour a day, up to 1.5 on Thursday. Core is the week. Overflow may slide into Week 5 without guilt. A long Thursday build spills into the weekend hour, never into Tue/Wed study.

## Gate: node1

- State on Dec 4: pi-node1 is down (SSD failure). etcd has 2 members, zero fault tolerance. Never reboot node2 and node3 at the same time.
- The replacement drive arrives Fri Dec 4. Rejoin steps: node-prep, health.sh, fsync test, then `k3s-server.sh join <node1-ip> <an-existing-server-ip>`. The K3s token comes from your password manager and never goes in chat or git.
- Thursday's Prometheus build needs 3 healthy etcd members. If node1 is not back by Thursday, Thursday becomes the node1 rejoin and Prometheus moves to Week 5 overflow.

## Versions (checked 2026-12-04)

- F5 NGINX Ingress Controller: docs.nginx.com releases page lists NIC 5.5.4 with Helm chart 2.6.4 (released 16 Jul 2026), tested on Kubernetes 1.29 to 1.36. Another NGINX docs page mentions 5.7 and 5.8, so the two pages disagree. On Monday run `helm show chart oci://ghcr.io/nginx/charts/nginx-ingress` and pin whatever it reports after reading that release's notes. Chart location is `oci://ghcr.io/nginx/charts/nginx-ingress`.
- AKS: 1.37 is the latest GA, 1.36 is the N-1 default for new clusters, 1.35 is N-2. Confirm for your region with `az aks get-versions --location <lab-region> --output table` before pinning.
- azurerm: stay on the version in your `.terraform.lock.hcl`. No provider upgrades this week.
- Prometheus and Grafana charts: NOT verified. Thursday step 1 looks them up and pins them.

## Monday: Kubernetes and ingress (60 min, core)

Goal: F5 NGINX controller beside Traefik, its own IngressClass, scoped by namespace label.

- Check: `kubectl get nodes`. Expect 2 Ready (3 if node1 is back).
- Decide coexistence: K3s's Traefik already owns ports 80 and 443 through ServiceLB. Do not fight it. Run the F5 controller as a NodePort Service and test with `curl -H "Host: ..." http://<node-ip>:<nodeport>/`.
- Confirm Helm value names first: `helm show values oci://ghcr.io/nginx/charts/nginx-ingress --version <pinned> | grep -n -i -E 'ingressClass|watchNamespaceLabel|nodePort'`. I give the complete values file after you paste that output.
- Files (repo pattern `k8s/ingress-f5/`): namespace.yaml, values.yaml, kustomization.yaml, apply.sh. Namespace goes in the YAML.
- The IngressClass exists before the controller starts. Label one app namespace so the controller watches it. Route one demo app.
- Predict: the Ingress with `ingressClassName` set to your new class answers through the NodePort.
- Break it, part 1: remove `ingressClassName`. Predict: Traefik serves it (K3s marks its class as default), not F5.
- Break it, part 2: remove the namespace label. Predict: F5 returns 404 for that host.

## Tuesday: AZ-700 core networking + AKS network design (60 min, core)

- Re-read the AZ-700 skills outline (core networking infrastructure is 25 to 30 percent) and note the outline date before studying.
- Lab, no new cost: in the spoke VM, run Network Watcher next hop and IP flow verify, and read effective routes and effective NSG rules.
- Break it: add a UDR sending 0.0.0.0/0 to None. Predict: next hop shows None and outbound traffic dies. Remove it.
- Write ADR 0004, AKS network design: Azure CNI Overlay, a pod CIDR that overlaps nothing (hub, spoke, 10.50.0.0/24), service CIDR, private cluster API with its private DNS zone linked to hub and spoke, egress through the load balancer for now.
- Decision: no Azure Firewall egress this week. It bills by the hour. UDR to a firewall or NVA moves to Week 5 overflow after a price check.
- Overflow: Tuesday notes into your week log.

## Wednesday: SC-500 identity and AKS in Terraform (60 min, core)

- Write the private AKS in `terraform/envs/lab-ephemeral` using the work layout (main, data, variables, outputs, locals). No locals for a value used once.
- Include: user-assigned identity, Entra ID RBAC with local accounts disabled and an admin group, OIDC issuer plus workload identity, lifecycle tag `ephemeral`, one small node pool.
- Run `terraform plan` locally. Expect Azure Policy (lab-baseline, allowed locations, lifecycle tag) to pass. If a policy denies something, that is the lesson: read the denial, fix the code.
- Overflow: ACR behind a private endpoint. Premium SKU is required for private endpoints, so price it first and keep it ephemeral.

## Thursday: Build day, Prometheus + Grafana on the Pi (90 min, core, gated on node1)

- Step 1: look up and pin current chart versions. Prometheus community chart (prometheus, with alertmanager and pushgateway off, node-exporter and kube-state-metrics on) and Grafana. Confirm where the Grafana chart now lives before adding a repo.
- Namespace `monitoring` in the YAML. Prometheus: scrape interval 60s, 7-day retention, size limit, resource limits sized for Pi 5 8GB, PVC on the SSD.
- Grafana admin password in a Secret created by `create-secrets.sh`. Prometheus as a provisioned datasource.
- Front door: Traefik Ingress `grafana.lab.internal` with a dnsmasq host-record on pi-gw. Tailscale Ingress is optional.
- Predict: all targets show `up == 1`.
- Break it: delete a node-exporter pod, then scale kube-state-metrics to 0. Predict: `up` drops to 0 for that target within about two scrape intervals.
- Rule from ground rules: Grafana alerts only on thresholds Kuma cannot see (disk, memory). No second up/down monitor.
- Overflow: Homepage card for Grafana.

## Friday: Integration (60 min)

- Core: commit the week's work with explicit `git add` paths. Open a PR from `lab/week-04`, watch `gh pr checks --watch`.
- Core: if the AKS plan is clean, apply it with `terraform-lab-dispatch`, prove the API is private (resolves to a private IP from the spoke VM, unreachable from your PC), then destroy. Check the budget afterward.
- Overflow: Kuma Push monitors for wow-nudge, lab-pulse, lab-digest.
- Log: 15 minutes in `docs/learning/week-04.md`. Claude gives the skeleton Monday and 3 to 5 lines Friday.

## Cost watch

- Budget is $150 a month. AKS control plane is on the free tier. Nodes bill by the hour, so keep to one or two small nodes and let `lab-nightly-cleanup` destroy them.
- Not this week: Azure Firewall, VPN gateway, Application Gateway.
- If the lab needs to stay up overnight, set `LAB_KEEP_UNTIL` to the next UTC date.

## Applied Skills (picked Dec 4)

- Secure Azure services and workloads with Microsoft Defender for Cloud regulatory compliance controls: best fit for SC-500 posture, and it matches the NIST audit-mode policy from Week 2.
- Configure and migrate to Azure Database for PostgreSQL: do before Week 10.
- Assessments are live labs in Microsoft's environment (about 2 hours, 72 hours between launches) and do not touch your Azure budget. Take them in a weekend hour or a spare Thursday.