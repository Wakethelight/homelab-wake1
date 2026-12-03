# Learning log

One entry per week, written in the Friday review (15 min). Short beats thorough.

## Benchmarks (Week 0)

Run `bash ~/pi/scripts/etcd-fsync-test.sh` on each node. Target: 99th percentile fdatasync under 10,000 usec (10 ms).

| Node | Drive | USB link (`lsusb -t`) | fsync p99 (usec) | Notes |
|---|---|---|---|---|
| pi-node1 | 1000MB/s SanDisk | | 627 | |
| pi-node2 | 600MB/s SanDisk | | 498 | |
| pi-node3 | 600MB/s SanDisk | | 627 | |

## Template

```
## Week N (start date): title
- **Shipped:**
- **Broke (and how I found it):**
- **Learned:**
- **Commands I looked up twice:**
- **Next week:**
```

## Week 0 (Nov 13-15 2026): Pi lab

- **Shipped:** deployed the pi lab, fully up now. performed smoke screen. Took a little to complete, but as expected
- **Broke (and how I found it):** the initial ssh key for the pi imager wasnt working. I figured it was something with the key. when I did a check in the authorized kkeys on the pi-gw, I noticed there was no key there. So I was screwing up something on the initial pi imager for the ssh key.
- **Learned:** it is required to paste into the keys when doing the PI imager to correctly do the public key. 
  - Spread rules count down nodes unless nodeTaintsPolicy: Honor is set.
  - Pods on an unreachable node stay Terminating until it returns. You can force-delete with --force --grace-period 0, the $now alias on the node, but only when you’re sure the node is really gone.
  - Kubernetes doesn’t rebalance on its own.
- **Commands I looked up twice:** n/a atm. 
- **Next week:** Azure foundation (see docs/week-01.md)


## Week 1 (Nov 16 2026): Azure Foundation

- **Shipped:** drills 1-5 guided, state storage account $sa  = "stlabtfstate19140", deployed budget, workflows for terraform for Github OIDC, deployed the test lab and destroyed it 
- **Broke:** pi-node2 dropped offline at 19:40, SSD likely browned out
  - Found it with `k describe node pi-node2` → `Kubelet stopped posting node status`
  - pi-node2 was still down after initial restart. restarted again and its up
  - one thing to note is ive been having a lot of trouble navigating vi whe on the pi nodes. whenever I press an arrow key to move around when in insert mode, it adds characters. theres also been some other issues. So I have been trying to learn nano instead as the behavior seems slightly more consistent
  - broke the workflow for github due to some syntax. need to get better at understanding and building my own workflow files. 
- **Learned:** 
  - a pending pod's answer is in the Events at the bottom of `describe`
  - the hardest part is needing to get used to pulling the yamls from the source in the kubernetes docs. if I can get like, a reference of where to look or what to pull from, I think that might be helful in the future. 
  - I didnt do the jsonpath parts for the drill 5 step 4. it seems very tedious to do. I might just need to get more practice with it. 
  - I definitely need to work on syntax for commands for creating namespace vs using namespace. 
  - deployed the lab terraform. its not following what I use at work where I have modules that I reference to then build things from. I might want to try and refactor my later labs to do that, but this is a lab env, so TBD.
  - a lot of the TF stuff I did I used auto complete to some extent. it kinda felt like cheating, but I do know its kinda normal at this point. I need to embrace it a little. but I still want to learn what things do. 

- **Commands I looked up twice:**
  ```bash
  k get endpointslices -l kubernetes.io/service-name=web
  ```
  
  had a hard time understanding all the git and gh commands as im not used to doing them. will need a lot more practice with those. 
 
  these 2 commands made little sense to me: 
  ```powershell
  gh pr create --fill
  gh pr checks --watch
  ```

  **Overall Notes**
  **SSH and access**
- `Permission denied (publickey)`: Imager key box only had the middle of the key. A public key is the whole line: `ssh-ed25519 AAAA... azure-lab`. Fixed by pushing the `.pub` over SSH with temporary password auth.
- Key named `id_ed25519_lab` isn't tried by default; needs `-i` or `IdentityFile` in `~/.ssh/config` (+ `IdentitiesOnly yes`).
- `ssh host 'sudo ...'` fails with "a terminal is required"; use `ssh -t`.
- Repeated passphrase prompts: start the `ssh-agent` service and `ssh-add` the key once.
- `.ssh` folder doesn't exist on a new machine until created; `config` must not end in `.txt`.
- Windows SSH rejects private keys with loose permissions; `icacls` to lock them to my user.

**Pi hardware**

- pi-node2 dropped its SSD once (ping worked, SSH reset, kubelet stopped). `usb_max_current_enable` was already 1 on all nodes. Watch item: if it recurs, photograph the HDMI console before rebooting, check `vcgencmd get_throttled`, swap cable/port.

**K3s / kubectl**

- K3s's built-in kubectl reads root-only `/etc/rancher/k3s/k3s.yaml` unless `KUBECONFIG` is set; it also prints `config.yaml: permission denied` warnings. Fixed with upstream kubectl in `~/.local/bin` + `export KUBECONFIG=$HOME/.kube/config`.
- `Get-PiKubeconfig.ps1` failed until step 16 (copying the kubeconfig to `~/.kube/config`) was done first.
- Smoke test pod stuck Pending with a node down: topology spread counts a down node as empty. Fix: `nodeTaintsPolicy: Honor`.
- Pods on an unreachable node stay `Terminating` until it returns. Kubernetes doesn't rebalance; `k rollout restart` re-spreads.
- `memory: 128 Mi` is invalid; no space (`128Mi`). Lowercase `m` = milli.
- Pod pinned via nodeSelector to a down node stays Pending; check `k get nodes` before blaming YAML.
- NetworkPolicy: no `create` command; copy from the docs ("Default policies"). Use `:set paste` in vim.
- Allowed client got "connection refused": `run --rm` test pods fire before the policy controller registers them. Test from long-lived pods with `k exec`. On K3s, blocked traffic can show "refused", not just a timeout.

**Git / GitHub**

- `New-LabIssues.ps1` milestone creation failed (`gh api -f` in PowerShell); rewrote to send JSON on stdin and be re-runnable.
- Workflows never ran: repo content sat in an `azure-lab/` subfolder; GitHub only reads `.github/workflows` at the repo root. Fixed with `git mv` to the root.
- PR workflow: branch, commit, push, PR, checks, merge, back to `main`, pull. Push more commits to the same branch to update an open PR.
- VS Code "Unable to resolve action" warnings = the extension, not GitHub. GitHub's checks are the source of truth.
- Downloaded zip files triggered security prompts; `Get-ChildItem -Recurse -File | Unblock-File`.

**Azure / Terraform / OIDC**

- `--query appID` returned nothing (JMESPath is case-sensitive: `appId`). Don't rerun `az ad app create`; app names aren't unique.
- PowerShell splits `-backend-config=backend.hcl` at the dot; quote it: `"-backend-config=backend.hcl"`.
- PowerShell strips `"` from args to native programs; pipe JSON into `gh variable set` instead.
- OIDC `AADSTS700213`: federated credential subject must match exactly. GitHub now sends `repo:Owner@id/repo@id:...`; the error message shows the real subject. Repo name was `homelab-wake1`, not `azure-lab`.
- VM `admin_ssh_public_key` placeholder (`AAAA...`) fails to decode; needs the real full public key line.

- Next week: Azure Policy as Code



## Week 2 (11/23): Azure Policy as code

- **Shipped:**
- deployed a new yaml for the lab dispatch
- deployed the new lab-region-enforcement policy
- deployed the lab nightly cleanup 
- deployed the NIST SP 800-53 Rev 5 in audit mode (G1) (Did NOT do G2)
- deployed the lab split. 
- deployed the week 02 lifecycle modules

- **Broke (and how I found it):**
- the job for checking the terraform in a PR to main seems to be failing during the fmt stage if it is not already formatted. the only real fix atm so far is I have to format myself. I wonder if there is a way for it to do the fmt and pass every time, so it fixes the files if the format is slightly off. 
- recognized that the vars for one of the yamls we created wasnt going to work because the tf vars. 
- **Learned:**
- practiced the namespace creation , switching context, doing doing the deploy as part of drill 6
- drill 7 took me a time or 2 for the job and cronjob, but that is just because of typos. dont really know the purpose though of the cronjob and job and why I would use them/create them. I also need to have more understanding and real world practice of config map and secrets, what they are used for, and how they tie into deployments/pods/etc. but I did do each of the steps just fine. 
- create ns creates the namespace. set-context --namespace sets your current context for what namespace you will be working in. essentiially you do it to change your current namespace to whatever namespace you want to default into, such as w2 from this week. the -n is used to specify a namespace to do things in based on the current command. such as k get pods -n rocketchat will get pods in the rocketchat namespace.
- did a little of the azure policy work, and it was intersting learning the ways it all binds together. I still need to get more familiar with its uses, and how I can grouop them up or how to do it in a more enterprise like manner. 
- **Commands I looked up twice:**
- still need to get a lot more familiar with kubernetes. more to follow. Just need reps for a few weeks I think. 
- **Next week:** Private Liink and Private DNS (week 3)
- **NOTES**
- I think I want to see if I can squeeze in a discord bot or something very soon, or atleast something each week that I can deploy for home that I can see and use to either interact with my lab, or interact with my learning, or just something that is cool and useful for my tech life. I want suggestions on this if possible so we can kind of use our imagination. my wife and I both like tech, but im not good about going out and learning or finding new things or ways I can improve my life/etc. 



## Week 3: Private Link and private DNS (2026-11-30 to 2026-12-04)

### What I built

**Core (Terraform)**
- lab-core: built the private DNS zone and linked it to the VNets.
- lab-ephemeral: added an ephemeral storage account and a private endpoint attached to it.

**Overflow (Kubernetes and home lab)**
- Discord webhook posts from the cluster: a `lab-pulse` CronJob (Secret for the webhook URL, ConfigMap for the message) and a daily `lab-digest` CronJob that reports node and pod status with a dashboard link.
- The digest runs as a read-only ServiceAccount (ClusterRole: get/list on nodes and pods) using `alpine/k8s:1.37.2`. It counts "N of EXPECTED nodes", so a missing node shows up.
- Uptime Kuma 2.5.11 in the `kuma` namespace: Deployment (Recreate), PVC for `/app/data`, SQLite, Service and a Traefik Ingress. Alerts go to a separate `#lab-alerts` Discord channel and webhook, configured in Kuma's UI.
- A name instead of an IP: `kuma.lab.internal`, via a dnsmasq `host-record` on pi-gw plus Tailscale split DNS (`lab.internal` to `10.50.0.1`).
- Everything lives in the repo (`k8s/pulse`, `k8s/kuma`, `pi/gateway/lab.conf`) and is applied with idempotent `apply.sh` scripts. node2 has a sparse clone (`k8s` and `pi/scripts`) using a read-only deploy key.

### The chain, in my own words

Name -> (public CNAME) -> privatelink name -> (private zone, linked VNet) -> IP -> PE -> storage

### What broke and how I knew

| Break | Symptom | Evidence that told me | Fix |
|---|---|---|---|
| Link deleted | Name resolved to a public IP and the connection timed out | DNS still showed the correct name, but the IP was public | Re-applied Terraform in lab-core to recreate the link to spoke1 |
| A record deleted | DNS check couldn't find the storage account (NXDOMAIN) | `server can't find saephwakelabpl1.blob.core.windows.net: NXDOMAIN` | Re-added the A record to the private zone |
| Connection rejected | Connection was rejected | | `az network private-endpoint-connection approve --id $pec --description "fixed"` |

### Why did Break 1 time out instead of returning an error?

The name resolved to the storage account's public IP, and the VM has no route to the internet (its default route goes nowhere), so the packets were dropped instead of refused.

### Kubernetes this week

- Services / DNS / Endpoints: ...
- The three failure signatures: ...

### What I learned

- A module only exposes what it declares as `output`; the root module can't read resources inside it.
- A webhook URL is a secret: create it with `read -rsp`, keep it in a Secret, never in git.
- dnsmasq only answered on `eth0`. Queries arriving over Tailscale needed `interface=tailscale0`. `Resolve-DnsName` respects Tailscale's rules; `nslookup` doesn't.
- `--rm` hides why a pod failed. Run without it and read the `describe` events. The first pull of a large image on a Pi is slow.
- Test an Ingress with `curl -H "Host: ..."` before touching DNS.
- GitHub Actions had an outage on Dec 2 (PR checks never started). Check the status page before retriggering.

### Also broke this week

- pi-node1's SSD went write-protected after power cycling (stuck in initramfs). I deleted the node, which removed its etcd member, leaving 2 of 2 servers. node1 still needs a new drive and a rejoin.
- A wrong state key in a local `backend.hcl` made the plan show 15 resources to add.

### Still open

- Replace node1's drive and rejoin it as a K3s server.
- Back up Kuma's PVC (Week 14 restic).
- Kuma can't report the whole cluster being down; consider an external dead-man's switch.

### Questions I still have

- Whice node will the pod land on, and does it matter without a PVC? Honestly I am not sure. I think it will land on the node with less things on it, so probably node 3. I dont think it will matter what node it lands on.

## Week 3 side quest: dashboard, Tailscale operator, Headlamp (Dec 2-3)

### What I deployed
- **Homepage dashboard** polished: dark theme, background image, solid cards via `custom.css`, Kuma widget, icon cards. Deployed with `kubectl apply -k .` (Kustomize).
- **Tailscale Kubernetes operator** (Helm, `tailscale` namespace). Homepage is now reachable at an `https://home.<tailnet>.ts.net` address from my phone, in addition to `*.lab.internal` through Traefik.
- **Headlamp** (Helm chart + Kustomize extras) as a Kubernetes web console, also exposed through a Tailscale Ingress. Admin and limited test ServiceAccounts, login by token.

### How it fits together
- Traefik stays as the LAN front door. The Tailscale operator is a second front door: each `Ingress` with `ingressClassName: tailscale` gets its own proxy pod that joins the tailnet and serves HTTPS.
- Repo pattern per app (`k8s/<app>/`): manifests + `kustomization.yaml` + `apply.sh`. Helm installs the chart; Kustomize holds everything else (namespace, RBAC, ingress).
- Kustomize `configMapGenerator` hashes ConfigMap names, so changing `bg.jpg` or `custom.css` rolls the pod automatically.

### Concepts to remember
- Tailscale OAuth client = scoped service principal. Tags are like ASGs, the ACL file is like NSG rules plus role assignments, MagicDNS is self-managing private DNS.
- Ingress through Tailscale needs MagicDNS and HTTPS enabled on the tailnet. Hostnames end up in public certificate transparency logs.
- `view` is read-only without Secrets. `edit` can read Secrets cluster-wide, so it is not a safe "medium" role.
- `kubectl auth can-i ... --as=system:serviceaccount:<ns>:<name>` is the quick way to test RBAC.

### Lessons learned (what broke)
| Problem | Cause | Fix |
|---|---|---|
| Pod stuck `ContainerCreating`, `configmap "homepage-bg" not found` | Applied with `-f` instead of `-k`, so Kustomize never rewrote the hashed name | `kubectl apply -k .` |
| `kubectl apply -f <dir>` fails with a `kustomization.yaml` in it | `Kustomization` is not a Kubernetes kind | Use `-k` |
| Config changes not showing up | `subPath` mounts never update live | Restart the pod, or use generated (hashed) ConfigMaps |
| Helm command ran in the wrong namespace with no credentials | Used PowerShell syntax (backtick, `$env:`) in bash | Bash uses `\` and `read -rs` for secrets. Check which shell before pasting. |
| Stale operator pod in `default`, `FailedMount ... operator-oauth not found` | Helm release left over from the failed first install | `helm list -A`, then `helm uninstall` in the wrong namespace |
| `serviceaccounts "headlamp-phone" not found` | Renamed accounts in `rbac.yaml`, kept the old name in the command | Check names with `kubectl -n headlamp get sa` |
| Headlamp Ingress `InvalidIngressBackend`, service not found | Ingress created in a different namespace than the Service | Ingress and its backend Service must be in the same namespace |
| Dark GitHub icon invisible on dark theme | Wrong icon variant | `github-light.png` |
| A typo (`test_size`) did nothing | Unknown config keys are silently ignored | Check key names against the docs first |
- webhooks accept structured JSON (embeds), not just text, and the dry-run switch let you test the payload without side effects. That's a pattern worth reusing in scripts that post, write or delete.
### At work I would check first

-

### Time spent: Mon 2 Tue 2 Wed 4 Thu __ Fri __