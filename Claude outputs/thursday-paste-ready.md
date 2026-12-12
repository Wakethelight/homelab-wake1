# Thursday 2026-12-10: paste-ready lines

Part 1 goes into `docs/learning/learning-week-04.md`, under the matching headings. Take what you want. Part 2 goes into `CLAUDE-CONTEXT.md`.

---

## Part 1: for docs/learning/learning-week-04.md

### Add under "Learned"

- Private DNS zone links are named resources. My break-it command used `link-spoke1`, but Terraform calls it `link-aks-spoke1`, so the delete hit nothing and `terraform plan` correctly said "no changes". Check the real names with `az network private-dns link vnet list` before a break drill.
- `terraform plan` showed `upgrade_settings` and `tags = {}` drifting on the AKS `default_node_pool`. Azure fills in defaults (10% surge, 0 drain, 0 soak) that the config does not declare. Declaring them, and tagging the pool with `module.tags.tags`, makes the plan clean.
- A scaled-to-zero target does not show `up == 0`. Service discovery drops it, so an exporter-gone alert has to use `absent()`.
- The Homepage Grafana widget reads server stats, and Grafana limits those to a server admin. An org Admin, Editor or Viewer, and a service account, cannot do it. I accepted the Grafana Admin flag on a dedicated `homepage` user as a lab trade-off.
- Tailscale Ingress gives HTTPS and needs no DNS record, so Grafana is tailnet-only, with `kubectl port-forward` as the fallback.

### Add under "Commands I looked up twice"

- `az network private-dns link vnet list -g rg-lab-core-net -z privatelink.eastus.azmk8s.io --query "[].name" -o tsv`
- `helm show chart oci://ghcr.io/prometheus-community/charts/prometheus | grep -E '^(version|appVersion):'` (same for the Grafana chart)
- `kubectl -n monitoring port-forward svc/prometheus-server 9090:80`

### Add under "Kubernetes this week"

- Prometheus chart 31.1.0 and Grafana chart 15.0.0 in namespace `monitoring`: 60 s scrape, 7 d or 8 GB retention, `local-path` PVCs (pinned to one node, not durable), Grafana at `https://grafana.tail1e129f.ts.net`. Imported dashboards 1860 and 15757.
- (Your own lines: what the targets check showed, `kubectl top pod` numbers, whether any target was down.)

### Add under "Questions I still have"

- What does Prometheus actually use in memory over a few days? The 150 to 400 Mi figure was an estimate.
- Should DNS move to a wildcard subdomain or cluster-driven DNS before more `lab.internal` apps arrive?
- Can GitHub Actions reach a private AKS cluster only through an in-network runner, or does `az aks command invoke` work with local accounts disabled?

---

## Part 2: for CLAUDE-CONTEXT.md

### Where I am

Replace the Thursday part of the Week 4 bullet with:

Thu 2026-12-10: Prometheus chart 31.1.0 and Grafana chart 15.0.0 in k8s/monitoring/ (namespace monitoring, 60 s scrape, 7 d or 8 GB retention, local-path PVCs, Grafana at https://grafana.tail1e129f.ts.net via Tailscale Ingress only, admin Secret grafana-admin). The Homepage Grafana card has a widget using the Grafana user `homepage`, which has the Grafana Admin flag (needed for server stats), stored in Secret homepage-grafana. Dashboards 1860 and 15757 imported.

### Ground rules (append)

- Grafana is tailnet-only (no lab.internal record). Break-glass is `kubectl -n monitoring port-forward svc/grafana 3000:80`. Exporter-gone alerts use `absent()`, not `up == 0`.
- Log file naming (decided 2026-12-10): my weekly logs are `docs/learning/learning-week-NN.md`. Claude gives pre-filled skeletons and the Friday 3 to 5 lines under that name. `LEARNING.md` is only the cross-week index, benchmarks and cheat sheet.
- Anything meant for copy and paste is delivered as a real .md file, not as chat text.

### Plans vs logs line (edit)

In the "Plans vs logs" ground rule, change `docs/learning/week-NN.md` to `docs/learning/learning-week-NN.md`, and `docs/learning/_template.md` can stay as the template source.

### Cluster workloads (add a bullet)

- monitoring namespace (k8s/monitoring/, built 2026-12-10): Helm releases prometheus (chart 31.1.0, Service prometheus-server:80) and grafana (chart 15.0.0, Service grafana:80, Tailscale Ingress grafana-ts). Alertmanager and pushgateway off, node-exporter and kube-state-metrics on. PVCs are local-path, pinned to one node, not backed up (Week 14 restic scope). Grafana only reads the admin Secret on first start; rotate with `grafana cli admin reset-admin-password`.

### Open items (add)

- Grafana user `homepage` is a server admin so the Homepage widget can read stats. Accepted for the lab.
- Monitoring PVCs are not backed up.
- Add the CI role-delegation (ADR 0005) lines only after the grant script has been run.

### LEARNING.md (separate cross-week file)

- Add an index line: `- [Week 4 (Dec 7 2026): F5 ingress, hub NVA, private AKS, Prometheus + Grafana](docs/learning/learning-week-04.md)`
