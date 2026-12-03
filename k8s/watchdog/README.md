# watchdog: the outside-the-cluster heartbeat

Uptime Kuma runs inside the cluster, so it cannot alert when the cluster is down, or when Kuma itself is down. This is the check from outside: a CronJob pings Healthchecks.io every 5 minutes, and Healthchecks.io alerts when a ping **stops**.

There are two checks, so the alert tells you which half broke:

| Healthchecks check | Pinged when | Silent means |
|---|---|---|
| `lab: cluster heartbeat stopped` | every run | the cluster cannot schedule, no node can run the pod, or the lab has no internet path or DNS |
| `lab: kuma stopped answering` | every run where Kuma answers HTTP | Kuma is down or not serving (and, if the first check is silent too, the cause is the cluster) |

- **CronJob** `healthchecks-ping` in the `pulse` namespace, every 5 minutes (UTC clock). Image `curlimages/curl:8.10.1` (same pinned tag as `lab-pulse`).
- **Secret** `healthchecks-ping`: key `url` (cluster check) and key `kuma_url` (Kuma check). Created by `create-secrets.sh`, never in git. `kuma_url` is optional: without it the Kuma probe is skipped.
- The Kuma probe is `GET http://uptime-kuma.kuma.svc.cluster.local:3001/`. Any HTTP status below 400 passes. It proves the Kuma process answers HTTP. It does not prove its monitors are running or its database is healthy.
- Each ping is a POST whose body is `ping from <node name>`, so the Healthchecks log shows which node ran it.
- If a ping or the probe fails, the Job exits non-zero, so `kubectl -n pulse get jobs` shows a Failed Job. The cluster ping is always sent first.

## When a check is silent: first moves

- Cluster check silent: `kubectl get nodes` from your phone or PC over Tailscale, then pi-gw, then the internet link.
- Only the Kuma check silent: `kubectl -n kuma get pod -o wide`, then `kubectl -n kuma logs deploy/uptime-kuma --tail=50`.
- Both silent: treat it as the cluster.

## Healthchecks.io settings (web UI, one time)

1. Create a free account at healthchecks.io.
2. Add two checks. Names that explain themselves in an alert: `lab: cluster heartbeat stopped` and `lab: kuma stopped answering`.
3. For both: Schedule Simple, **Period 5 minutes, Grace Time 10 minutes**.
4. Integrations: enable one you will actually see on your phone for both checks (email always exists; confirm any other integration is offered on your plan). Do not use `#lab-alerts` through Kuma for these: Kuma is the thing being watched.
5. Copy both ping URLs (`https://hc-ping.com/<uuid>`). Paste them only into `create-secrets.sh`.

How the states work: Up, then **Late** when `last ping + period` passes (no alert), then **Down** when the grace time also passes (alert). So an alert arrives about **15 minutes after the last good ping**. The grace lets one skipped run, or a Kuma restart of a minute or two, pass without a false alarm.

## Deploy

```bash
cd ~/homelab-wake1 && git pull
./k8s/watchdog/create-secrets.sh   # prompts for both URLs; Enter keeps a stored value
./k8s/watchdog/apply.sh
```

`apply.sh` refuses to run if the Secret is missing, and warns if `kuma_url` is missing.

## Test

```bash
kubectl -n pulse create job --from=cronjob/healthchecks-ping hc-test
kubectl -n pulse wait --for=condition=complete job/hc-test --timeout=150s
kubectl -n pulse logs job/hc-test
kubectl -n pulse delete job hc-test
```

Expect three lines: `cluster ping: HTTP 200 in 0.4s`, `kuma probe: HTTP 200 in 0.0s`, `kuma ping: HTTP 200 in 0.4s` (times vary). Both checks in the Healthchecks dashboard go to Up.

## Break it on purpose

Stop the cluster heartbeat:

```bash
kubectl -n pulse patch cronjob healthchecks-ping -p '{"spec":{"suspend":true}}'
# Late about 5 min after the last ping, Down plus alert about 15 min after it (both checks)
kubectl -n pulse patch cronjob healthchecks-ping -p '{"spec":{"suspend":false}}'
```

Stop Kuma only:

```bash
kubectl -n kuma scale deploy/uptime-kuma --replicas=0
# cluster check stays Up; the kuma check goes Late, then Down plus alert about 15 min after its last ping
kubectl -n kuma scale deploy/uptime-kuma --replicas=1
```

While Kuma is scaled down, the Kuma dashboard, status pages and Homepage's Kuma tiles are unavailable. That is expected.

## Notes

- `startingDeadlineSeconds: 120` matters here. Without it, a CronJob suspended or stalled for more than 100 missed runs (about 8 hours at 5 minutes) refuses to schedule again ("too many missed start times") until you fix it. With it, only misses inside the last 2 minutes count.
- `concurrencyPolicy: Forbid` and `activeDeadlineSeconds: 180`: a hung pod cannot pile up runs, and a stuck run is killed.
- Rotate a URL: reset it in Healthchecks, run `create-secrets.sh`, paste the new one, press Enter at the other prompt.
- Possible later upgrade: a Kuma HTTP monitor that calls the Kuma check's ping URL would prove Kuma's own scheduler is running, not only that its web server answers. It would keep the URL in Kuma's database (not in git, and not backed up yet).