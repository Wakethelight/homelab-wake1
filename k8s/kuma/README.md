# Uptime Kuma

Uptime monitoring and status pages for the lab, in the `kuma` namespace. Alerts go to the `#lab-alerts` Discord channel.

- Image: `louislam/uptime-kuma:2.5.11` (pinned; arm64).
- Dashboard: `http://kuma.lab.internal` (Traefik Ingress; needs the dnsmasq host-record on pi-gw and Tailscale split DNS) or `http://10.50.0.12:30301` (NodePort 30301 on any node; lab network only).
- Status pages: `/status/lab`, `/status/apps`, `/status/gw`.
- Data: PVC `uptime-kuma-data` (2Gi, local-path). It is tied to **one node**; `kubectl -n kuma get pod -o wide` shows which.

## Deploy

```bash
cd ~/homelab-wake1 && git pull
./k8s/kuma/apply.sh
```

## After a fresh deploy (done in the web UI; Kuma keeps this in its database, not in git)

1. Open the dashboard and create the admin account straight away. Store the password in a password manager.
2. Settings, Notifications, Setup Notification: type Discord, paste the `#lab-alerts` webhook URL, Test. Turn on "Default enabled".
3. Add monitors (interval 60s, retries 2):

| Name | Type | Host | Port |
|---|---|---|---|
| pi-node1 SSH | TCP Port | 10.50.0.11 | 22 |
| pi-node2 SSH | TCP Port | 10.50.0.12 | 22 |
| pi-node3 SSH | TCP Port | 10.50.0.13 | 22 |
| pi-gw SSH | TCP Port | 10.50.0.1 | 22 |
| K3s API (node2) | TCP Port | 10.50.0.12 | 6443 |
| K3s API (node3) | TCP Port | 10.50.0.13 | 6443 |

4. Status Pages: create the slugs `lab`, `apps` and `gw`, and add the monitors.

## Push monitors (the job reports to Kuma, not the other way round)

| Name | Type | Heartbeat Interval | Retries | Fed by |
|---|---|---|---|---|
| wow-weekly job | Push | 691200 s (8 days) | 0 | `wow-weekly` CronJob (Tuesday 14:00 UTC) through the `wow-kuma-push` Secret |

Set up after a fresh deploy:

1. In Kuma: Add New Monitor, type Push, name `wow-weekly job`, Heartbeat Interval `691200`, Retries `0`, Save. Copy the Push URL it shows.
2. On node2: `./k8s/wow/create-kuma-push-secret.sh` and paste the URL. Only the token is kept; the script points it at `http://uptime-kuma.kuma.svc.cluster.local:3001`.
3. `./k8s/wow/apply.sh`.

How it signals:

- Job exits 0: the job pushes `status=up`.
- Job exits non-zero (for example Discord rejected the post): it pushes `status=down` right away, so you do not wait for the window.
- Job never runs, or the push is lost: no heartbeat for 8 days, so Kuma marks it down. The 8 days are 7 for the weekly cadence plus 1 day of slack.
- `wow.sh` handles a failed Raider.IO lookup per character and still exits 0, so a partial lookup failure shows as a red embed in Discord, not as a Kuma alert.
- If the `wow-kuma-push` Secret does not exist, `wow-weekly` still runs and simply skips the push (the Secret reference is optional).

## Notes

- Webhook URLs and push tokens are never committed.
- Backups: the PVC is not backed up yet (planned with restic in Week 14).
- Limitation: Kuma runs on the cluster, so it cannot report the whole cluster being down. The outside check is the Healthchecks.io heartbeat in `k8s/watchdog/`.
- If Kuma itself dies while the cluster is healthy, the second Healthchecks.io check (`lab: kuma stopped answering`, also in `k8s/watchdog/`) alerts. It proves Kuma answers HTTP, not that its monitors are running.