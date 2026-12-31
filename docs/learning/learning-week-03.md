# Week 3 (2026-11-30 to 2026-12-04): Private Link and private DNS

## What I built

**Core (Terraform)**

- lab-core: built the private DNS zone and linked it to the VNets.
- lab-ephemeral: added an ephemeral storage account (a module, public access off) and a private endpoint attached to it. Proved from the spoke VM that the name resolves to the private IP and an anonymous request is refused (409 `PublicAccessNotPermitted` from `10.61.2.x`).

**Overflow (Kubernetes and home lab)**

- Discord webhook posts from the cluster: a `lab-pulse` CronJob (Secret for the webhook URL, ConfigMap for the message) and a daily `lab-digest` CronJob that reports node and pod status with a dashboard link.
- The digest runs as a read-only ServiceAccount (ClusterRole: get/list on nodes and pods) using `alpine/k8s:1.37.2`. It counts "N of EXPECTED nodes", so a missing node shows up.
- Uptime Kuma 2.5.11 in the `kuma` namespace: Deployment (Recreate), PVC for `/app/data`, SQLite, Service and a Traefik Ingress. Alerts go to a separate `#lab-alerts` Discord channel and webhook, configured in Kuma's UI.
- A name instead of an IP: `kuma.lab.internal`, via a dnsmasq `host-record` on pi-gw plus Tailscale split DNS (`lab.internal` to `10.50.0.1`).
- Everything lives in the repo (`k8s/pulse`, `k8s/kuma`, `pi/gateway/lab.conf`) and is applied with idempotent `apply.sh` scripts. node2 has a sparse clone (`k8s` and `pi/scripts`) using a read-only deploy key.

## The chain, in my own words

Name -> (public CNAME) -> privatelink name -> (private zone, linked VNet) -> IP -> PE -> storage

## What broke and how I knew

| Break | Symptom | Evidence that told me | Fix |
|---|---|---|---|
| Link deleted | Name resolved to a public IP and the connection timed out | DNS still showed the correct name, but the IP was public | Re-applied Terraform in lab-core to recreate the link to spoke1 |
| A record deleted | DNS check couldn't find the storage account (NXDOMAIN) | `server can't find saephwakelabpl1.blob.core.windows.net: NXDOMAIN` | Re-added the A record to the private zone |
| Connection rejected | Connection was rejected | I see that DNS actually points to the public IP, not the private IP anymore, different than was referenced. I also see a http code of 000 again with no remote ip. I do see the connection status as rejected though. the connection also does timeout. | I had to recreate the private endpoint |

## Why did Break 1 time out instead of returning an error?

The name resolved to the storage account's public IP, and the VM has no route to the internet (its default route goes nowhere), so the packets were dropped instead of refused.

## Kubernetes this week

- Services / DNS / Endpoints: this is done. move on. 
- The three failure signatures: This is done. move on
- Hands-on from the overflow work:
  - A CronJob's env from a ConfigMap or Secret is read when the job starts, so test with a fresh Job (`kubectl create job --from=cronjob/...`).
  - A read-only ServiceAccount plus ClusterRole plus ClusterRoleBinding lets a pod `get`/`list` cluster resources.
  - Test an Ingress with `curl -H "Host: ..."` before touching DNS.

## What I learned

- A module only exposes what it declares as `output`; the root module can't read resources inside it.
- A webhook URL is a secret: create it with `read -rsp`, keep it in a Secret, never in git.
- dnsmasq only answered on `eth0`. Queries arriving over Tailscale needed `interface=tailscale0`. `Resolve-DnsName` respects Tailscale's rules; `nslookup` doesn't.
- `--rm` hides why a pod failed. Run without it and read the `describe` events. The first pull of a large image on a Pi is slow.
- GitHub Actions had an outage on Dec 2 (PR checks never started). Check the status page before retriggering.
- A webhook accepts structured JSON (embeds), not just text, and a dry-run switch lets me test the payload without side effects. Worth reusing in any script that posts, writes or deletes.
- A placeholder inside a code block I pasted (`...unchanged...`) is real code once it's pasted. Always paste complete files.

## Also broke this week

- pi-node1's SSD went write-protected after power cycling (stuck in initramfs). I deleted the node, which removed its etcd member, leaving 2 of 2 servers (no fault tolerance, so don't reboot node2 and node3 together). node1 still needs a new drive and a rejoin.
- A wrong state key in a local `backend.hcl` made the plan show 15 resources to add.

## Overflow 2: dashboard, Tailscale operator, Headlamp (Dec 2-3)

**What I deployed**

- **Homepage dashboard**, polished: dark theme, background image, solid cards via `custom.css`, Kuma widgets, icon cards. Deployed with `kubectl apply -k .` (Kustomize).
- **Tailscale Kubernetes operator** (Helm, `tailscale` namespace). Homepage is now reachable at an `https://home.<tailnet>.ts.net` address from my phone, in addition to `*.lab.internal` through Traefik.
- **Headlamp** (Helm chart plus Kustomize extras) as a Kubernetes web console, also exposed through a Tailscale Ingress. Admin and limited test ServiceAccounts, login by token.

**How it fits together**

- Traefik stays as the LAN front door. The Tailscale operator is a second front door: each `Ingress` with `ingressClassName: tailscale` gets its own proxy pod that joins the tailnet and serves HTTPS.
- Repo pattern per app (`k8s/<app>/`): manifests, `kustomization.yaml` and `apply.sh`. Helm installs the chart; Kustomize holds everything else (namespace, RBAC, ingress).
- Kustomize `configMapGenerator` hashes ConfigMap names, so changing a mounted file rolls the pod automatically.

**Concepts to remember**

- A Tailscale OAuth client is like a scoped service principal. Tags are like ASGs, the ACL file is like NSG rules plus role assignments, and MagicDNS is self-managing private DNS.
- An Ingress through Tailscale needs MagicDNS and HTTPS enabled on the tailnet. Hostnames end up in public certificate transparency logs.
- `view` is read-only without Secrets. `edit` can read Secrets cluster-wide, so it is not a safe "medium" role.
- `kubectl auth can-i ... --as=system:serviceaccount:<ns>:<name>` is the quick way to test RBAC.

**What broke**

| Problem | Cause | Fix |
|---|---|---|
| Pod stuck `ContainerCreating`, `configmap "homepage-bg" not found` | Applied with `-f` instead of `-k`, so Kustomize never rewrote the hashed name | `kubectl apply -k .` |
| `kubectl apply -f <dir>` fails with a `kustomization.yaml` in it | `Kustomization` is not a Kubernetes kind | Use `-k` |
| Config changes not showing up | `subPath` mounts never update live | Restart the pod, or use generated (hashed) ConfigMaps |
| Helm command ran in the wrong namespace with no credentials | Used PowerShell syntax (backtick, `$env:`) in bash | Bash uses `\` and `read -rs` for secrets. Check which shell before pasting. |
| Stale operator pod in `default`, `FailedMount ... operator-oauth not found` | Helm release left over from the failed first install | `helm list -A`, then `helm uninstall` in the wrong namespace |
| `serviceaccounts "headlamp-phone" not found` | Renamed accounts in `rbac.yaml`, kept the old name in the command | Check names with `kubectl -n headlamp get sa` |
| Headlamp Ingress `InvalidIngressBackend`, service not found | Ingress created in a different namespace than the Service | An Ingress and its backend Service must be in the same namespace |
| Dark GitHub icon invisible on dark theme | Wrong icon variant | `github-light.png` |
| A typo (`test_size`) did nothing | Unknown config keys are silently ignored | Check key names against the docs first |

## Overflow 3: WoW reminder (Dec 3)

**What I deployed**

- Two CronJobs in the `pulse` namespace, `wow-weekly` (Tuesday, about an hour before reset) and `wow-nudge` (Thursday and Sunday), running one script, `wow.sh`, with a mode argument.
- It reads the Raider.IO public API (no auth) for five characters on two realms, configured as `Name:Realm` entries in a ConfigMap. It posts one Discord embed per character: score, runs this week, and the key level behind each Great Vault slot, with the side bar color showing vault progress.
- Its own Secret (`wow-webhook`) and Discord channel, separate from `lab-pulse`. Script and manifests are in `k8s/wow/`.
- Homepage `customapi` cards for the same characters (score, runs, best key), refreshed every 15 minutes.

**Learned**

- Schedules stay in UTC because WoW reset is fixed in UTC and doesn't move with daylight saving.
- Per-character failure handling (`if ! J=$(curl ...)`) means one bad lookup doesn't kill the whole message. `// []` in jq handles a week with zero runs.
- A `DRY=1` mode prints the JSON instead of posting, so I can iterate without spamming the channel.
- Homepage `customapi`: field paths are dot-separated and numeric segments index arrays (`mythic_plus_scores_by_season.0.scores.all`); `format: size` counts an array; the default refresh is 10 seconds, so always set `refreshInterval` for third-party APIs.
- Dashboards with Raider.IO data can lag; an empty runs list early in the week isn't necessarily a bug.

## Overflow 4: Kuma alerting, DNS fix, Homepage config split (Dec 3)

**What I did**

- Built monitors and two more status pages in Kuma (gateway and apps), added them to Homepage as Uptime Kuma widgets, and showed more fields (`fields: [...]`) on each card.
- Fixed intermittent `ENOTFOUND` for `home.lab.internal` inside the cluster by adding a `coredns-custom` ConfigMap that forwards `lab.internal` to pi-gw (`10.50.0.1`). A 20-lookup test from the Kuma pod went from mixed to 20 out of 20. My likely explanation: CoreDNS was resolving through the nodes' own upstream resolvers, which don't all know `lab.internal`. I didn't check `resolv.conf` to confirm.
- Split Homepage's single `config.yaml` into real files in `k8s/homepage/config/` (`settings`, `services`, `widgets`, `bookmarks`, `kubernetes`) and a `configMapGenerator`. The restart step in `apply.sh` is no longer needed, because a content change gives a new hashed name and rolls the pod. Deleted the old hand-written ConfigMap.
- Built lab-api (FastAPI) and replaced the shell digest. Pure logic in summary.py is unit-tested with stdlib only; cluster.py imports kubernetes lazily.
- GHCR packages default to private, so a first pull fails with a 403 until the package is made public.
- imagePullPolicy: IfNotPresent plus a mutable tag means node2 keeps the cached image, so bump the tag (now 0.1.2) for every release.
- A pod in CrashLoopBackOff still has phase Running; check the container's waiting reason too.
- CI imports only summary.py, so a bad main.py passes tests: run python -m py_compile locally.
**Learned**
- Homepage returns 400 when the request's `Host` header isn't in `HOMEPAGE_ALLOWED_HOSTS`. A monitor calling the Service name needs a `Host` header set, or the name added to the allow-list.
- `ENOTFOUND` is a DNS failure, so it points away from Traefik and the app.
- Kuma runs inside the cluster, so it can't alert when the cluster is down. That needs a check from outside.
- The VS Code error "Incorrect type. Expected Symfony Services Configuration" on `services.yaml` is just the YAML extension matching a schema by file name. It doesn't affect Homepage, and I chose to ignore it.
- Homepage's Kuma widget only shows counts, uptime and incidents. It can't list individual monitors.
- A dashboard card shows a green/red dot per service with `siteMonitor`, but it only does HTTP checks.

## Overflow 5: outside watcher with Healthchecks.io (Dec 3)

**What I deployed**

- A `healthchecks-ping` CronJob in `pulse` (every 5 minutes, files in `k8s/watchdog/`) that pings two Healthchecks.io checks, both Period 5 min and Grace 10 min. The cluster check is pinged on every run. The Kuma check is pinged only when Kuma's Service answers HTTP. The ping URLs live in one Secret made by `create-secrets.sh`.
- `wow-weekly` now reports to a Kuma Push monitor with an 8-day window: `status=up` on success and `status=down` right away on failure. The Secret is optional, so the job still runs without it.

**Learned**

- A dead-man's switch alerts on absence. A check goes Up, then Late when last ping plus period passes, then Down when the grace time also passes, so the alert lands about 15 minutes after the last good ping.
- A silent check cannot say why (cluster, node, internet). One check per failure domain makes the alert name the cause.
- A frequent CronJob needs `startingDeadlineSeconds`. Without it, more than 100 missed runs (about 8 hours at 5 minutes) and the controller stops scheduling it until fixed.
- With 2 etcd members, rebooting node2 or node3 alone takes the API down, so the pings pause until it returns. The 15-minute tolerance absorbs a normal reboot. For longer maintenance, pause the check in Healthchecks.
- Both break-it tests worked: suspending the CronJob (cluster check) and scaling Kuma to 0 (Kuma check).

**What broke (found by comparing the committed repo)**

| Problem | Cause | Fix |
|---|---|---|
| `k8s/pulse/create-secrets.sh` never created a Secret | The committed file was a byte-for-byte copy of `apply.sh` | Replaced it with a real script. A rebuild from the repo would have left `lab-pulse` and `lab-digest` failing. |
| `k8s/watchdog/README.md` was committed empty | Not found | Rewrote and recommitted it. Check `wc -c` on node2 after a pull. |

## Still open

- Replace node1's drive and rejoin it as a K3s server.
- Back up Kuma's PVC (Week 14 restic).
- A Kuma Push monitor for the other CronJobs (wow-nudge, lab-pulse, lab-digest). wow-weekly is done.
- Optional: a Homepage tile for Healthchecks. It needs a read-only API key stored as a Secret. I held off for now because the tile cannot show a full cluster outage.
- Possible upgrade: a Kuma HTTP monitor that calls the Kuma check's ping URL, to prove Kuma's scheduler runs and not only its web server.
- Next projects: Pi-hole or AdGuard in front of dnsmasq, node exporter plus Prometheus and Grafana, and the ops API.
- Optional: a Homepage status list built from Kuma's two status-page endpoints with a small `jq` join.

## Questions I still have

- Which node will the Homepage pod land on, and does it matter without a PVC? Honestly I'm not sure. I think it lands on the node with less on it, probably node3, and I don't think it matters which node. It did land on node2. But I wonder if it did that because thats where I ran the apply

## At work I would check first

- At work, I want to create a dashboard or something in azure that would be helpful to give something like a snapshot of the environment. Though I dont know what that really looks like. Maybe I need help creating a list of things I should check first in an azure environment each day to get more familiar.

## Time spent: Mon 2, Tue 2, Wed 4, Thu 4, Fri __
