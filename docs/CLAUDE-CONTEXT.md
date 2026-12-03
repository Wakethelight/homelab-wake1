# Homelab context (update after each session)

## Hardware and network
- pi-gw (Pi 4): 10.50.0.1. dnsmasq (DHCP + DNS for lab.internal), nftables, Tailscale subnet router.
- pi-node1/2/3 (Pi 5): 10.50.0.11/12/13. K3s servers (control-plane + etcd), USB SSD boot.
- pi-node1 is DOWN (SSD failure). Replacement drive pending. etcd has 2 members and ZERO fault tolerance: never reboot node2 and node3 at the same time.
- Access: Tailscale (phone + PC). Split DNS sends *.lab.internal to 10.50.0.1. CoreDNS forwards lab.internal to pi-gw via the coredns-custom ConfigMap.

## Cluster workloads (repo: k8s/<name>/ with apply.sh)
- pulse namespace: lab-pulse + lab-digest CronJobs (Discord #lab-pulse); wow-weekly + wow-nudge CronJobs (Raider.IO to a separate Discord channel, embeds). Secrets via create-secrets.sh.
- kuma: Uptime Kuma 2.x (PVC, Traefik ingress kuma.lab.internal), status pages lab/apps/gw, alerts to #lab-alerts.
- homepage: Wake Lab dashboard (kustomize; config files in k8s/homepage/config/), Kuma widgets, Raider.IO customapi cards, home.lab.internal + Tailscale hostname.
- headlamp: Kubernetes console over Tailscale.
- Tailscale operator in the tailscale namespace.

## Repo layout
- terraform/{envs/guardrails,envs/lab-core,envs/lab-ephemeral,modules/}; state in storage account stlabtfstate19140 (rg-lab-tfstate, container tfstate), one key per env; local backend.hcl and terraform.tfvars are git-ignored.
- pi/ (gateway config, node scripts), k8s/, docs/week-NN.md, LEARNING.md, ROADMAP.md, scripts/New-LabIssues.ps1.
- GitHub Actions run only on terraform/** changes.

## Where I am
- Week 3 (Private Link and private DNS), ahead of schedule. Parts A-F done (storage account behind a private endpoint, private DNS zone, proved from the spoke VM).

## Open items
- Kuma monitors and alerts (in progress); outside-the-cluster watcher (Healthchecks.io idea).
- Pin the Homepage image tag (currently :latest).
- Pi-hole/AdGuard in front of dnsmasq; node exporter + Prometheus + Grafana.
- Ops API (FastAPI, allowlisted actions, Tailscale identity header).
- Replace pi-node1's SSD and rejoin it as a K3s server; back up the Kuma PVC (Week 14 restic).
- docs/week-03.md has stale spots (storage naming, "403 is good news" should include 409).