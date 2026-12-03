# Homelab context (update after each session)

## Hardware and network
- pi-gw (Pi 4): 10.50.0.1. dnsmasq (DHCP + DNS for lab.internal), nftables, Tailscale subnet router.
- pi-node1/2/3 (Pi 5): 10.50.0.11/12/13. K3s servers (control-plane + etcd), USB SSD boot.
- pi-node1 is DOWN (SSD failure). Replacement drive pending. etcd has 2 members and ZERO fault tolerance: never reboot node2 and node3 at the same time. Rebooting either one alone also takes the API down until it returns.
- Access: Tailscale (phone + PC). Split DNS sends *.lab.internal to 10.50.0.1. CoreDNS forwards lab.internal to pi-gw via the coredns-custom ConfigMap.

## Cluster workloads (repo: k8s/<name>/ with apply.sh)
- pulse namespace: lab-pulse + lab-digest CronJobs (Discord #lab-pulse); wow-weekly + wow-nudge CronJobs (Raider.IO to a separate Discord channel, embeds). Secrets via create-secrets.sh. wow-weekly also pushes up/down to the Kuma Push monitor "wow-weekly job" (8-day interval) through the optional Secret wow-kuma-push (k8s/wow/create-kuma-push-secret.sh).
- watchdog (k8s/watchdog/, pulse namespace): healthchecks-ping CronJob every 5 min. Check 1 (cluster heartbeat) is pinged on every run. Check 2 (Kuma answers HTTP) is pinged only when Kuma's Service responds. Both checks use Period 5 min and Grace 10 min, so an alert lands about 15 min after the last good ping. Secret healthchecks-ping (keys url, kuma_url) via create-secrets.sh; Enter keeps a stored value. Image curlimages/curl:8.10.1 (newer tags exist; arm64 for 8.23.0 was not verified).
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
- Overflow done: outside-the-cluster watcher (Healthchecks.io, two checks), tested by suspending the CronJob and by scaling Kuma to 0.

## Open items
- Kuma Push monitors for the other CronJobs (wow-nudge, lab-pulse, lab-digest). wow-weekly is done.
- Possible upgrade: a Kuma HTTP monitor that calls the Kuma check's ping URL, to prove Kuma's scheduler runs.
- Pi-hole/AdGuard in front of dnsmasq; node exporter + Prometheus + Grafana.
- Ops API (FastAPI, allowlisted actions, Tailscale identity header).
- Replace pi-node1's SSD and rejoin it as a K3s server; back up the Kuma PVC (Week 14 restic).