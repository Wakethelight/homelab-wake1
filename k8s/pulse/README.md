# lab-pulse and lab-digest

Discord posts from the lab cluster, in the `pulse` namespace.

- **lab-pulse**: CronJob that posts a short "the homelab is alive" message.
- **lab-digest**: CronJob that posts a daily node and pod summary with a dashboard link. Runs as the read-only ServiceAccount `pulse-reader` (RBAC in `digest-rbac.yaml`).

Both post to the `#lab-pulse` Discord channel. Image for the digest: `alpine/k8s:1.37.2` (kubectl, curl, jq; arm64).

## Deploy

```bash
cd ~/homelab-wake1 && git pull
./k8s/pulse/create-secrets.sh   # only on a new cluster or to rotate the webhook
./k8s/pulse/apply.sh
```

`create-secrets.sh` prompts for the webhook URL. The URL is never stored in this repo.

## Test

```bash
kubectl -n pulse create job --from=cronjob/lab-digest digest-test
kubectl -n pulse create job --from=cronjob/lab-pulse pulse-test
kubectl -n pulse delete job digest-test pulse-test
```

A message should appear in `#lab-pulse`. The first run on a node is slow while the image pulls.

## Settings

Edit `configmaps.yaml`, then run `apply.sh`:

- `EXPECTED`: how many nodes there should be (a missing node shows as "2 of 3").
- `DASHBOARD_URL`: link to the Kuma status page.
- Schedule: `0 12 * * *` (UTC) in `digest.yaml`.

## Rotate the webhook

Delete the webhook in Discord, create a new one, run `create-secrets.sh`. Nothing else changes.
