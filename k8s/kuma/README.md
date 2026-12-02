# Uptime Kuma

Uptime monitoring and a status page for the Pis, in the `kuma` namespace. Alerts go to the `#lab-alerts` Discord channel.

- Image: `louislam/uptime-kuma:2.5.11` (pinned; arm64).
- Dashboard: `http://10.50.0.12:30301` (NodePort 30301 on any node; lab network only).
- Status page: `http://10.50.0.12:30301/status/lab`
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
| pi-node3 SSH | TCP Port | <node3 IP> | 22 |
| pi-gw SSH | TCP Port | 10.50.0.1 | 22 |
| K3s API (node2) | TCP Port | 10.50.0.12 | 6443 |
| K3s API (node3) | TCP Port | <node3 IP> | 6443 |

4. Status Pages: create slug `lab`, add the monitors.

## Notes

- Webhook URLs are never committed.
- Backups: the PVC is not backed up yet (planned with restic in Week 14).
- Limitation: Kuma runs on the cluster, so it cannot report the whole cluster being down.