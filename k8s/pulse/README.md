# lab-pulse and lab-digest

Discord posts from the lab cluster, in the `pulse` namespace.

- **lab-pulse**: CronJob that posts a short "the homelab is alive" message.
- **lab-digest**: CronJob that posts a daily node and pod summary with a dashboard link. Runs the Python app in `lab-api/` (`python -m app.digest`) as the read-only ServiceAccount `pulse-reader` (RBAC in `digest-rbac.yaml`).
- **lab-api**: Deployment and Service (`lab-api.pulse.svc:8080`). Read-only JSON at `/api/v1/status` for Homepage, and `/healthz`. ClusterIP only, no ingress, no auth.

Both CronJobs post to the `#lab-pulse` Discord channel. Image for the digest and the API: `ghcr.io/wakethelight/lab-api:0.1.0` (arm64, public package, built by `.github/workflows/lab-api.yml` on merge to main).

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
kubectl -n pulse logs job/digest-test            # expect: discord answered 204
kubectl -n pulse create job --from=cronjob/lab-pulse pulse-test
kubectl -n pulse delete job digest-test pulse-test
kubectl -n pulse run curl --rm -i --restart=Never --quiet --image=curlimages/curl:8.10.1 -- curl -s http://lab-api:8080/api/v1/status
```

A message should appear in `#lab-pulse`.

## Settings

Edit `configmaps.yaml`, then run `apply.sh`. Both the digest and the API read the `lab-digest` ConfigMap:

- `EXPECTED`: how many nodes there should be (a missing node shows as "2 of 3").
- `DASHBOARD_URL`: link to the Kuma status page.
- Schedule: `0 12 * * *` (UTC) in `digest.yaml`.

The API reads `EXPECTED` at startup, so restart it after a change: `kubectl -n pulse rollout restart deploy/lab-api`.

## Releasing a new image

Change code under `lab-api/`, merge to main, wait for the `lab-api` workflow. To ship a new version, bump `VERSION` in the workflow and the image tag in `lab-api.yaml` and `digest.yaml` together. The `0.1.0` tag is mutable (each merge re-pushes it); the `sha-<commit>` tag is the immutable one.

## Rotate the webhook

Delete the webhook in Discord, create a new one, run `create-secrets.sh`. Nothing else changes.