# Week 3: Private Link and Private DNS (and turning "can't reach X" into a checklist)

**Plan slot:** Week 3 of 14 (ROADMAP: starts Mon Nov 30)
**Budget:** Mon 30-45 min (Kubernetes) plus 20 min setup, then about 1 hour on each other weekday. Minimum viable day is still 15 minutes.
**Shells:** bash on `pi-node1` for Part K. Windows PowerShell 5.1 for everything else. A few short scripts run **on the Azure VM** through `az vm run-command` (called out when they do).
**Repo:** `Wakethelight/homelab-wake1`

Every part is marked **core** or **overflow**. Core is the week. Overflow may slide into next week without guilt.

---

## 0. What we're building

By the end of this week you will have:

- **A Kubernetes session behind you (Part K).** Services, Endpoints and DNS: look up a Service from a pod, break and fix a Service selector, and write a NetworkPolicy that still allows DNS. Built on last week's reps: `$do` and `k explain`, namespaces (create vs use), jsonpath and custom-columns.
- **A private DNS zone and a private endpoint subnet in `lab-core`** (permanent, applied on merge).
- **A storage account behind a private endpoint in `lab-ephemeral`** (public network access disabled, which your Week 2 policy requires anyway), applied with the button and destroyed nightly.
- **Proof from the spoke VM** that the same name resolves to a private IP inside the VNet and to a public IP outside it.
- **Three deliberate breaks, each diagnosed from the symptom:** unlink the zone, delete the DNS record, reject the endpoint connection.
- **A runbook:** [docs/runbooks/cant-reach-x.md](runbooks/cant-reach-x.md), "Can't reach X: the checks I run in order".
- **A decision record (ADR 0003)** on the state account's exemption, instead of risking the backend.
- **Habits that stop the repeat failures:** `scripts/Invoke-LabChecks.ps1` (fmt, actionlint, and the list of folders to `git add`) and the PR loop spelled out with every path.
- **Overflow:** a ConfigMap, Secret and CronJob drill with a real purpose, a "lab-pulse" CronJob that posts to your phone or Discord, the Applied Skill, and ADR 0002's price column.

How the pieces fit:

```text
 spoke VM  vm-spoke1-test  (snet-spoke1-app, 10.61.1.0/24)
   │  1. asks Azure DNS (168.63.129.16):  <acct>.blob.core.windows.net ?
   ▼
 public DNS answers with a CNAME  ->  <acct>.privatelink.blob.core.windows.net
   │  2. spoke1 is LINKED to the private zone privatelink.blob.core.windows.net,
   │     so the zone answers that name with  A 10.61.2.x   (no link = you get the public IP)
   ▼
 VM opens TCP 443 to 10.61.2.x  ->  private endpoint (snet-spoke1-pe, 10.61.2.0/24)
   ▼
 storage account (public network access: Disabled)
```

### Every new resource: ephemeral or permanent, and why

| Resource | Lives in | Lifecycle | Why |
|---|---|---|---|
| Subnet `snet-spoke1-pe` | `lab-core` | **permanent** | Subnets cost nothing. The ephemeral endpoint attaches to it by name, like the VM does. |
| Private DNS zone `privatelink.blob.core.windows.net` | `lab-core` | **permanent** | No hourly meter: a small monthly fee per zone plus queries (confirm in the calculator, ADR 0002 column). It must outlive the nightly destroy so every VNet keeps a working view of the zone. |
| Two VNet links (hub, spoke1) | `lab-core` | **permanent** | Links are configuration, not a billed resource. Same lifecycle as the zone they belong to. |
| Resource group `rg-lab-eph-privatelink` | `lab-ephemeral` | **ephemeral** | Built with the `resource-group` module, so the `lifecycle` tag is mandatory. Holds everything below. |
| Storage account | `lab-ephemeral` | **ephemeral** | Near-zero idle cost, but with public access off it is useless without its endpoint, so it follows the endpoint's lifecycle. |
| Private endpoint (plus its NIC and the A record its zone group writes) | `lab-ephemeral` | **ephemeral** | It bills **per hour**. Left on all month it lands above the $5 per-resource cap in ADR 0002 (check the current rate on the pricing page). |

### Decisions already made for you (read before you start)

1. **The state account does not get a private endpoint this week.** Every workflow that runs `terraform init` (PR plan, merge apply, the dispatch button, the nightly cleanup) reaches the state over the public internet from GitHub-hosted runners, and so do you from your PC. Turning public access off would break all of them, including the nightly destroy, so ephemeral resources would keep billing. We rehearse the same pattern on a throwaway account and you write ADR 0003 on Friday.
2. **Storage accounts must have `public_network_access_enabled = false`.** Not a choice: `lab-baseline` denies anything else. That is also why a private endpoint is the only way in.
3. **The spoke VM has no route to the internet** (the default route in `lab-core` points at an appliance that does not exist). So `apt install dnsutils` will fail, and a connection to a *public* storage IP **times out instead of returning 403**. `scripts/vm/dns-check.sh` copes with both.
4. **PowerShell 5.1 reminders for this week:** use `curl.exe`, not `curl` (the alias is `Invoke-WebRequest`); pipe `ConvertFrom-Json` into a variable first; quote `"-backend-config=..."` and `"-chdir=..."`; create files in VS Code, not `Set-Content`.

### Plan

| Slot | Time | What | Parts | Core / overflow |
|---|---|---|---|---|
| Mon | 20 min | Setup PR: ROADMAP, README, ADR 0002, issue script, checks script | 0 | core |
| Mon | 30-45 min | **Kubernetes session** on the Pis: Services, DNS, Endpoints, NetworkPolicy | K (Drills 9-11) | core |
| Tue (foundation) | 60 min | `lab-core`: PE subnet, private DNS zone, VNet links; PR, merge, verify | A | core |
| Wed (policy and security) | 60 min | `lab-ephemeral`: storage plus private endpoint; apply with the button; prove it from the VM; policy proof | B | core |
| Thu (dev + IaC) | 60 min | Break and fix it three ways; make fmt painless | C, D | core |
| Fri (integration) | 60 min | Runbook, ADR 0003, clean-up check, `LEARNING.md`, issue checklist | E | core |
| Overflow | 1-2 hours | Drill 12 (ConfigMap, Secret, CronJob), lab-pulse, Applied Skill, ADR price column | F, K Drill 12 | overflow |

Part G is the wrap-up checklist and notes template.

### Keeping the lab up for the week without paying for it

The nightly destroy runs at **04:23 UTC**, which is **23:23 the evening before** in US Eastern (winter). `LAB_KEEP_UNTIL` is a **UTC** date, and the job skips when today's UTC date is on or before it. So:

| I want the lab to survive the night of (local) | Set `LAB_KEEP_UNTIL` to |
|---|---|
| Tue Dec 1 | `2026-12-02` |
| Wed Dec 2 | `2026-12-03` |
| Thu Dec 3 | `2026-12-04` |

Rule: **local date of the evening, plus one day.** The VM still shuts itself down at 21:00 Eastern (compute stops billing), so a paused lab costs roughly the private endpoint's hourly rate. This guide sets it once on Wednesday (Part B) so Thursday's break/fix needs no rebuild.

---

## Part 0: Setup (Mon, core, 20 min)

### Step 0.1: Check your tools and context

```powershell
az account show --query "{name:name, id:id}" -o table
gh auth status
git --version
terraform version
actionlint -version
```

**You should see:** your lab subscription (not a work one), `Logged in to github.com`, version numbers for git, Terraform and actionlint.

**Why:** every command this week changes things in whatever subscription `az` points at. Check first.

**Calendar check (2 minutes):** today is Cyber Monday. Your ROADMAP says to verify the Linux Foundation's CKA offer before paying. Look at training.linuxfoundation.org once, decide, move on. The exam is booked in Week 8, so there is no rush beyond the sale.

### Step 0.2: Start from a clean `main` and make a branch

```powershell
cd <your repo root>
git switch main
git pull
git status
git switch -c week3/setup
```

**You should see:** `nothing to commit, working tree clean` before you branch.

### Step 0.3: Unpack the Week 3 pack

The pack is `week-03-pack.zip`, laid out from the repo root. Unblock it, then expand it **over the repo root**:

```powershell
Unblock-File "$HOME\Downloads\week-03-pack.zip"
Expand-Archive -Path "$HOME\Downloads\week-03-pack.zip" -DestinationPath . -Force
Get-ChildItem -Recurse -File | Unblock-File
git status --short
```

**You should see exactly these ten paths** (six modified, four new):

```text
 M .github/workflows/terraform.yml
 M README.md
 M ROADMAP.md
 M docs/adr/0002-resource-lifecycle.md
 M scripts/New-LabIssues.ps1
 M terraform/envs/guardrails/main.tf
?? docs/runbooks/
?? docs/week-03.md
?? scripts/Invoke-LabChecks.ps1
?? scripts/vm/
```

If anything else shows up, stop: you were not on a clean `main`. If Git prints `LF will be replaced by CRLF` for the `.ps1` files later, that is normal; `.gitattributes` sets `.ps1` to CRLF.

**Why `-Force`:** six of these files already exist and the pack replaces them. Because you started from a clean `main`, `git diff` shows exactly what changed.

### Step 0.4: Read what changed (5 min, this is the learning)

```powershell
git diff --stat
git diff .github/workflows/terraform.yml terraform/envs/guardrails/main.tf docs/adr/0002-resource-lifecycle.md
```

**You should see:** the two `.github` and `terraform` changes are **comments only**. The ADR change fixes the status typo, records that the nightly cleanup is built, and classifies the private endpoint (**ephemeral**) and the private DNS zone (**permanent**). `ROADMAP.md`, `README.md` and `New-LabIssues.ps1` now describe `lab-core` and `lab-ephemeral` instead of a single `lab` environment.

### Step 0.5: Run the checks (this is the new habit)

```powershell
.\scripts\Invoke-LabChecks.ps1
```

**You should see:** `Formatting is clean.`, `Workflows are clean.`, the changed paths, and a ready-made line such as `git add .github README.md ROADMAP.md docs scripts terraform`.

**Why:** you asked for `terraform fmt -recursive terraform` and `actionlint` before **every** commit, and for the exact `git add` paths. The script does both, and builds the path list from what actually changed, so a folder like `.github` cannot hide behind "PR as before". It never stages anything itself.

### Step 0.6: Commit with explicit paths, PR, merge

```powershell
git add .github/workflows/terraform.yml README.md ROADMAP.md docs scripts terraform/envs/guardrails/main.tf
git status
```

**You should see:** every file under **Changes to be committed** and nothing under *not staged* or *Untracked*. If something is still untracked, you missed a path: add it now.

```powershell
git commit -m "docs: Week 3 guide; update ROADMAP, README, ADR 0002 and issue script for lab-core/lab-ephemeral; add checks script"
git push -u origin week3/setup
gh pr create --fill
gh pr checks --watch
```

What those two `gh` commands do (they confused you in Week 1):

- `gh pr create --fill` opens a pull request and fills the title and description from your commit message, so there is no prompt.
- `gh pr checks --watch` stays on the PR's CI checks and updates until they finish, instead of you refreshing the web page.

**You should see in the CI plan:** `guardrails` and `lab-core` report no changes. `lab-ephemeral` will show **to add** (the Week 2 VM) if the lab is currently destroyed, because its state is empty. That is normal: the PR only plans, it never applies `lab-ephemeral`.

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
```

### Step 0.7: Update this week's issue checklist

```powershell
.\scripts\New-LabIssues.ps1 -UpdateOnly '^Week 3 '
gh issue list --state open
```

**You should see:** `Issue #<n> body rewritten: Week 3 (Nov 30-Dec 6): Private Link and private DNS`. The `-UpdateOnly` pattern matches only Week 3, so the checkboxes on Weeks 1 and 2 stay ticked. Also note the "Week of 2026-11-30" issue the Monday workflow opened: that is the daily-hour reminder, separate from this checklist.

### Step 0.8: Pre-flight on Azure (5 min)

```powershell
$rgs = az group list -o json | ConvertFrom-Json
$rgs | Select-Object name, location, @{n='lifecycle';e={$_.tags.lifecycle}} | Format-Table -AutoSize
az policy assignment list --query "[].{name:name, enforce:enforcementMode}" -o table
gh variable list
```

**You should see:**

- Every resource group with a `lifecycle` of `permanent` or `ephemeral`. A blank on `NetworkWatcherRG` (Azure created it, not Terraform) is fixed with `az group update --name NetworkWatcherRG --set tags.project=azure-lab tags.lifecycle=permanent`.
- `lab-allowed-locations` and `lab-baseline` as `Default` (enforcing), and `lab-nist-800-53-r5` as `DoNotEnforce`.
- No `LAB_KEEP_UNTIL` in the variable list yet. Ignore any Defender `SecurityCenterBuiltIn` findings you meet this week.

---

# Part K: Kubernetes session (Mon, core, 30-45 min, guided)

**Goal:** understand what sits between a name and a pod: **DNS -> Service -> Endpoints -> pod**, and what breaks at each step. It is the same chain you will diagnose in Azure on Thursday (**name -> private IP -> path -> endpoint**), so the habit carries over.

**How this works:** do each drill guided once now. Next Monday opens with the timed replays of Weeks 1-2 (see the ROADMAP); redo Drills 9-11 from memory when you have a spare 10 minutes. Keep [k8s-reference.md](../k8s-reference.md) open in a tab (the "DNS for Services and Pods" and "Debug Services" pages are in its bookmark table).

**Time:** warm-up 5, Drill 9 (15), Drill 10 (8), Drill 11 (12). The **30-minute version** is warm-up, Drill 9 and Drill 10. Drill 12 is **overflow**.

**Week 2 reps built in** (tagged **[W2 rep]**): namespaces create vs use, generate YAML with `$do`, `k explain`, custom-columns and jsonpath. If you can do those lines without opening Week 2, that is the real test.

## Warm-up (5 min)

```bash
ssh pi-node1
```

On the node:

```bash
bash ~/pi/scripts/health.sh | grep -A1 -E 'root device|power'
k get nodes
k get pods -A | grep -v -E 'Running|Completed'
k get events -A --sort-by=.lastTimestamp | tail -5
```

**You should see:** a root device on `/dev/sda*` and `throttled=0x0`, 3 nodes `Ready`, only the header line from the `grep -v`, and a few unremarkable events. Anything odd on `pi-node2`: photograph the HDMI console before rebooting (your standing watch item).

## Drill 9: Services, Endpoints and DNS (15 min)

**Goal:** see every hop between a name and a pod, and read DNS from inside the cluster.

**1. Namespace, then a Deployment you generate, not type [W2 rep]**

```bash
mkdir -p ~/drills && cd ~/drills
k create ns w3
k config set-context --current --namespace=w3
k config view --minify | grep namespace
k create deploy web --image=nginx --replicas=2 $do > web.yaml
k explain service.spec.selector
k apply -f web.yaml
k rollout status deploy/web
```

**You should see:** `namespace: w3`, the `selector` field documented by `k explain` (you will edit it on purpose in Drill 10), and `deployment "web" successfully rolled out`.

**2. A Service, also generated [W2 rep]**

```bash
k expose deploy web --port=80 $do > svc.yaml
cat svc.yaml
k apply -f svc.yaml
```

**You should see:** `selector: app: web` and `port: 80` in the YAML. `k expose` copied the Deployment's selector into the Service for you.

**3. Follow the chain: Service -> EndpointSlice -> pods**

```bash
k get svc web
k get endpointslices -l kubernetes.io/service-name=web
k get ep web
k get pods -l app=web -o wide
```

**You should see:** the Service has a ClusterIP; the EndpointSlice and the Endpoints list the **same two IPs** as the pods. (`k get ep` may print a deprecation warning about Endpoints in newer Kubernetes; the drill still works. The EndpointSlice is the newer object.)

**Why:** a Service is a stable name and IP. The **selector** matches pods by label, and the control plane keeps the list of **ready** pod IPs in EndpointSlices. `kube-proxy` on each node turns a connection to the ClusterIP into a connection to one of those IPs.

**4. Read it out as a table [W2 rep: custom-columns and jsonpath]**

```bash
k get ep web -o custom-columns=NAME:.metadata.name,IPS:.subsets[*].addresses[*].ip
k get svc web -o jsonpath='{.spec.selector}'; echo
k get endpointslices -l kubernetes.io/service-name=web -o jsonpath='{range .items[*].endpoints[*]}{.addresses[0]}{"\n"}{end}'
```

**You should see:** the two pod IPs, then `{"app":"web"}`, then the two IPs again, one per line.

**5. Look up the Service by name, from inside a pod**

Two helper pods: one with DNS tools, one with `wget`. Both stay running so you can `exec` into them.

```bash
k run dnsutils --image=registry.k8s.io/e2e-test-images/agnhost:2.39 --command -- sleep 3600
k run client --image=busybox:1.36 -- sleep 3600
k get pods -w
```

Wait until both are `Running`, then press Ctrl-C. Now ask DNS:

```bash
k exec dnsutils -- nslookup web
k exec dnsutils -- nslookup web.w3.svc.cluster.local
k exec dnsutils -- cat /etc/resolv.conf
```

**You should see:** the Service's ClusterIP in both answers, and a `resolv.conf` like:

```text
search w3.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.43.0.10
options ndots:5
```

(A LAN search domain from `pi-gw` may be appended. If `agnhost` fails to pull, use `busybox:1.36` for both pods and `nslookup` from busybox.)

**Why:** `web` is short, so the resolver tries the **search list** in order: `web.w3.svc.cluster.local` answers. From another namespace you must say `web.w3`. `ndots:5` means any name with fewer than five dots gets the search list tried first, which is also why external lookups cost extra queries.

**6. Look at CoreDNS itself (read only, do not edit)**

```bash
k -n kube-system get deploy,svc -l k8s-app=kube-dns
k -n kube-system get cm coredns -o jsonpath='{.data.Corefile}'; echo
k exec dnsutils -- nslookup kubernetes.io
```

(If the first command prints nothing, use `k -n kube-system get deploy,svc | grep -i dns`.)

**You should see:** the `coredns` Deployment and `kube-dns` Service (`10.43.0.10`), a Corefile with a `kubernetes cluster.local ...` block (answers cluster names itself) and `forward . /etc/resolv.conf` (everything else goes to the **node's resolver**, which is `pi-gw`). The last command proves the forward works.

**Azure parallel, to remember on Tuesday:**

| Cluster | Azure |
|---|---|
| CoreDNS answers `*.cluster.local` | A private DNS zone answers `*.privatelink.*` |
| `forward . /etc/resolv.conf` for everything else | Azure DNS (`168.63.129.16`) forwards to public DNS |
| Pod's `resolv.conf` points at `10.43.0.10` | A VNet uses Azure DNS unless you set a custom DNS server |
| A name that resolves to a Service with **no endpoints** | A name that resolves to a private endpoint whose connection is **rejected** |

## Drill 10: Break and fix a Service selector (8 min)

**Goal:** learn that DNS working does not mean the service works, and which command tells you.

```bash
k patch svc web -p '{"spec":{"selector":{"app":"wbe"}}}'
k get ep web
k exec dnsutils -- nslookup web
k exec client -- wget -qO- -T 3 http://web
```

**You should see:** `ep web` shows `<none>` (or empty `ENDPOINTS`), `nslookup` **still returns the ClusterIP**, and `wget` fails fast with `Connection refused`.

**Diagnose in this order (write it in your notes):**

1. Does the name resolve? Yes. So DNS is not the problem.
2. Does the Service have endpoints? No. So the problem is behind the name.
3. Compare the selector with the pod labels: `k get svc web -o jsonpath='{.spec.selector}'; echo` and `k get pods --show-labels`. `wbe` does not match `web`.

**Fix and prove it:**

```bash
k patch svc web -p '{"spec":{"selector":{"app":"web"}}}'
k get ep web
k exec client -- wget -qO- -T 3 http://web | head -4
```

**You should see:** two endpoint IPs again and the first lines of the nginx welcome page.

**The table that becomes your runbook:**

| What you see | What it means |
|---|---|
| `bad address 'web'` / `NXDOMAIN` | DNS is broken or blocked |
| Resolves, then **immediate** `Connection refused` | Name is fine; **nothing behind it** (no endpoints, wrong selector, nothing listening) |
| Resolves, then **hangs** and times out | Something drops the traffic (NetworkPolicy, firewall, route) |

## Drill 11: A NetworkPolicy that still allows DNS (12 min)

**Goal:** lock a pod's egress down and keep it working. Locking egress and forgetting DNS is the classic mistake. The Azure version is an NSG or firewall deny rule that also blocks `168.63.129.16`.

NetworkPolicy has no `k create`. Open the **Network Policies** page from `k8s-reference.md`, find **Default policies**, copy the "default deny all egress" example, and compare it with the file below. (Practice finding the page, same as Week 2.)

**1. Deny all egress from the `client` pod**

```bash
cat > np-deny.yaml <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: client-deny-egress
spec:
  podSelector:
    matchLabels:
      run: client
  policyTypes:
  - Egress
YAML
k explain networkpolicy.spec.egress.to
k apply -f np-deny.yaml
k exec client -- wget -qO- -T 3 http://web
```

**You should see:** after a few seconds, `wget: bad address 'web'`. The **name** failed, not the connection: DNS is part of egress, and you just blocked it. (On K3s a blocked path may show as "refused" instead of a timeout. Always test from long-lived pods with `k exec`, as you learned in Week 1, never `run --rm`.)

**2. Allow DNS and only the `web` pods**

```bash
cat > np-allow.yaml <<'YAML'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: client-allow-dns-and-web
spec:
  podSelector:
    matchLabels:
      run: client
  policyTypes:
  - Egress
  egress:
  - to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: kube-system
      podSelector:
        matchLabels:
          k8s-app: kube-dns
    ports:
    - protocol: UDP
      port: 53
    - protocol: TCP
      port: 53
  - to:
    - podSelector:
        matchLabels:
          app: web
    ports:
    - protocol: TCP
      port: 80
YAML
k apply -f np-allow.yaml
k exec client -- wget -qO- -T 3 http://web | head -4
k exec client -- wget -qO- -T 3 http://example.com
```

**You should see:** the nginx page for `web`, then for `example.com` a **timeout** (`download timed out`), not `bad address`: the name resolved (DNS is allowed) but the connection is not.

**Why:** NetworkPolicies are **additive**. The deny policy has no rules, the allow policy adds two, and the pod gets the union. The `to:` block with both `namespaceSelector` **and** `podSelector` in one item means "pods matching both", so only CoreDNS is reachable on port 53.

## Drill 12: Why ConfigMap, Secret, Job and CronJob? (overflow, 15-20 min)

You said you did every step in Week 2 but don't know **why** you would create these. Here each one earns its place on the same `web` Service.

| Object | What it is | Where it shows up in this lab |
|---|---|---|
| ConfigMap | Settings and small files, kept **outside** the image | Today: the web page. Week 7: Helm values become ConfigMaps. |
| Secret | The same, for values you must not print. **Base64, not encryption**: anyone who can `get` it can read it. | Today: a token. Week 5: Key Vault via the CSI driver replaces hand-made Secrets. |
| Job | A task that **runs to completion** once (a migration, a one-off backup) | `k create job --from=cronjob/...` to test a CronJob now |
| CronJob | A Job on a **schedule** | Today: a probe. Week 14: restic backups to Blob. |

**1. A ConfigMap mounted into the Deployment as a file**

```bash
echo '<h1>web v1 from a ConfigMap</h1>' > index.html
k create cm web-page --from-file=index.html
nano web.yaml
```

In `web.yaml`, add `volumeMounts` under the container (same level as `name:` and `image:`, 8 spaces) and `volumes` under the pod spec (same level as `containers:`, 6 spaces):

```yaml
        volumeMounts:
        - name: page
          mountPath: /usr/share/nginx/html
```

```yaml
      volumes:
      - name: page
        configMap:
          name: web-page
```

```bash
k apply -f web.yaml
k rollout status deploy/web
k exec client -- wget -qO- -T 3 http://web
```

**You should see:** `web v1 from a ConfigMap`. The page is now configuration, not part of the image.

**2. Change it without rebuilding anything**

```bash
echo '<h1>web v2</h1>' > index.html
k create cm web-page --from-file=index.html $do | k apply -f -
sleep 90
k exec client -- wget -qO- -T 3 http://web
```

**You should see:** `web v2` after a minute or two, with **no restart** (a harmless "missing last-applied annotation" warning from `apply` is expected). Mounted ConfigMaps refresh; ConfigMaps used as environment variables do not, until the pod restarts.

**3. A Secret as an environment variable**

```bash
k create secret generic web-token --from-literal=TOKEN=abc123
k set env deploy/web --from=secret/web-token
k rollout status deploy/web
k exec deploy/web -- printenv TOKEN
k get secret web-token -o jsonpath='{.data.TOKEN}' | base64 -d; echo
```

**You should see:** `abc123` twice. The second command is the point: a Secret is readable by anyone allowed to `get` it, which is why RBAC on Secrets matters (Week 5).

**4. A CronJob that probes the Service every minute**

```bash
k create cronjob web-probe --image=busybox:1.36 --schedule="*/1 * * * *" $do -- sh -c 'wget -qO- -T 3 http://web >/dev/null && echo "$(date) web OK" || echo "$(date) web FAIL"' > probe.yaml
k apply -f probe.yaml
k create job probe-now --from=cronjob/web-probe
k logs job/probe-now
```

**You should see:** a line ending in `web OK`. (The NetworkPolicies only select `run: client`, so the probe is unaffected.)

Now break the selector again (Drill 10's `patch` with `wbe`), wait two minutes, read the newest job's log (`k get jobs`, then `k logs job/<name>`), and see `web FAIL`. Fix it and watch the next run recover. **That is what a CronJob is for:** something that checks, backs up or cleans on a timer, with every run kept as a Job whose logs you can read.

## Clean up and log it

```bash
k config set-context --current --namespace=default
k delete ns w3
```

Add two lines to `LEARNING.md`: what you did, and what confused you. **Done when** you can say, without looking, the three answers in Drill 10's table (`bad address`, `refused`, `timed out`), and you have written a NetworkPolicy that allows DNS.

---

# Part A: `lab-core`: the private DNS foundation (Tue, core, ~60 min)

**Goal:** add the permanent pieces: a subnet for private endpoints, the `privatelink.blob.core.windows.net` zone, and links from the hub and spoke VNets to it. Nothing here bills by the hour, so it applies on merge like the rest of `lab-core`.

## Step A.1: Concepts first (10 min, read once)

| Term | One line |
|---|---|
| Service endpoint | A route from a subnet to a service's **public** IP over the Azure backbone. The service keeps its public address and gets a firewall rule for your subnet. No private IP. |
| Private endpoint (PE) | A **NIC with a private IP in your subnet**, mapped to **one sub-resource of one service instance** (here: the `blob` endpoint of one storage account). Public access can then be turned off. |
| Private DNS zone | A DNS zone that **only linked VNets can see**. |
| `privatelink.*` zone | Azure's public DNS answers `acct.blob.core.windows.net` with a CNAME to `acct.privatelink.blob.core.windows.net`. Your private zone of that name answers the second name with the PE's private IP. The public DNS name never changes; only who answers the `privatelink` name does. |
| VNet link | What makes a VNet use a zone. **Peering does not carry it.** Every VNet that must resolve privately needs its own link. |
| DNS zone group | A setting on the PE that writes the A record into the zone when the PE is created, and removes it when the PE is destroyed. |

**Why you care at work:** the zone names differ by cloud. In Azure Government, for example, the blob zone is `privatelink.blob.core.usgovcloudapi.net`, not `windows.net`. The per-service, per-cloud list is on Microsoft Learn under **Azure Private Endpoint private DNS zone values**. Never copy a zone name from a commercial-cloud example into a Government design without checking it there.

**Also at work:** with an on-premises network or a hub that hosts DNS, the usual pattern is the zone linked to the hub, plus **Azure DNS Private Resolver** for on-premises lookups. The Private Resolver bills by the hour, so it would be ephemeral here. Not this week.

## Step A.2: Branch

```powershell
git switch main
git pull
git switch -c week3/core-private-dns
```

## Step A.3: Add the private endpoint subnet

Open `terraform/envs/lab-core/network.tf` in VS Code and **add this to the bottom of the file** (keep everything above it):

```hcl
# ---- Private endpoint subnet (Week 3) ---------------------------------------------------------
# Private endpoints get their own subnet. With network policies Disabled, the NSG and the route
# table on snet-spoke1-app do NOT apply to traffic that goes to a private endpoint here.
resource "azurerm_subnet" "spoke1_pe" {
  name                              = "snet-spoke1-pe"
  resource_group_name               = module.rg_net.name
  virtual_network_name              = azurerm_virtual_network.spoke1.name
  address_prefixes                  = ["10.61.2.0/24"]
  private_endpoint_network_policies = "Disabled"
}
```

**Argument notes:**

- `address_prefixes`: `10.61.2.0/24` sits inside spoke1's `10.61.0.0/16`, next to the app subnet `10.61.1.0/24`.
- `private_endpoint_network_policies = "Disabled"`: with this setting, **NSGs and route tables are not applied to traffic going to a private endpoint** in this subnet. That is why the VM can reach the PE even though the app subnet's default route is a black hole. Switching it to `NetworkSecurityGroupEnabled` or `RouteTableEnabled` makes them apply; know this one for the exam.

## Step A.4: Create `private-dns.tf`

Create `terraform/envs/lab-core/private-dns.tf` (in VS Code, not `Set-Content`):

```hcl
# Private DNS for Private Link. Permanent: a zone has no hourly meter, only a small monthly fee
# per zone plus queries (ADR 0002). One zone per Private Link sub-resource type; blob first.
resource "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = module.rg_net.name
  tags                = module.tags.tags
}

# A zone only answers VNets that are LINKED to it. No link, no private answer.
locals {
  blob_zone_links = {
    hub    = azurerm_virtual_network.hub.id
    spoke1 = azurerm_virtual_network.spoke1.id
  }
}

resource "azurerm_private_dns_zone_virtual_network_link" "blob" {
  for_each = local.blob_zone_links

  name                  = "link-${each.key}"
  resource_group_name   = module.rg_net.name
  private_dns_zone_name = azurerm_private_dns_zone.blob.name
  virtual_network_id    = each.value
  registration_enabled  = false
  tags                  = module.tags.tags
}
```

**Argument notes:**

- Private DNS zones have **no `location`**: they are global. (`lab-allowed-locations` ignores `global`; if it ever objects, the error names the assignment.)
- `for_each` over a map gives one link per VNet, with stable names (`link-hub`, `link-spoke1`). Add a spoke later by adding one line.
- `registration_enabled = false`: **autoregistration** would write every VM's name into the zone. You want a zone that only holds private-endpoint records.
- `tags`: zones and links take the same tag map as everything else. The `lifecycle` rule is only *enforced* on resource groups, but tag everything anyway so the sweeper and cost reports can tell what is what.

## Step A.5: Add the outputs

`lab-core`'s `outputs.tf` is the contract that `lab-ephemeral` relies on. **Append** these two outputs to `terraform/envs/lab-core/outputs.tf`:

```hcl
output "spoke1_pe_subnet_name" {
  description = "Subnet for private endpoints in spoke 1."
  value       = azurerm_subnet.spoke1_pe.name
}

output "private_dns_zone_blob_name" {
  description = "Private DNS zone that blob private endpoints register in."
  value       = azurerm_private_dns_zone.blob.name
}
```

## Step A.6: Check, then commit with explicit paths

```powershell
.\scripts\Invoke-LabChecks.ps1 -Validate
```

**You should see:** `terraform fmt` printing the names of any files it fixed (my HCL is aligned by hand, but fmt has the last word), `Formatting is clean.`, `Workflows are clean.`, `Success! The configuration is valid.` three times, and a `git status` listing exactly:

```text
 M terraform/envs/lab-core/network.tf
 M terraform/envs/lab-core/outputs.tf
?? terraform/envs/lab-core/private-dns.tf
```

If `validate` fails, it names the file and line. Fix that, re-run the script, and do not commit until it is clean.

```powershell
git add terraform/envs/lab-core
git status
git commit -m "lab-core: private endpoint subnet, privatelink.blob zone, VNet links"
git push -u origin week3/core-private-dns
gh pr create --fill
gh pr checks --watch
```

**You should see in the CI plan:** `lab-core`: `Plan: 4 to add, 0 to change, 0 to destroy.` (the subnet, the zone, two links). `guardrails`: no changes. `lab-ephemeral`: the usual VM resources to add, because it is destroyed. Open the `lab-core` plan output and find all four resources.

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
gh run list --limit 3
gh run watch
```

**You should see:** a `terraform` run on `main` whose **apply** job runs for `guardrails` and `lab-core` only.

## Step A.7: Verify in Azure

```powershell
az network private-dns zone list --resource-group rg-lab-core-net -o table
az network private-dns link vnet list --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net -o table
az network vnet subnet show --resource-group rg-lab-core-net --vnet-name vnet-spoke1 --name snet-spoke1-pe --query "{prefix:addressPrefix, policies:privateEndpointNetworkPolicies}" -o json
```

**You should see:** the zone with `0` record sets, two links (`link-hub`, `link-spoke1`) in `Completed` provisioning and `Registration = False`, and the subnet `10.61.2.0/24` with network policies `Disabled`.

---

# Part B: `lab-ephemeral`: storage behind a private endpoint (Wed, core, ~60 min)

**Goal:** an ephemeral storage account with public access off, a private endpoint with a DNS zone group, applied by the button. Then prove, from the VM, that the name resolves privately.

## Step B.1: Branch

```powershell
git switch main
git pull
git switch -c week3/ephemeral-private-link
```

## Step B.2: Tell the provider not to use the storage data plane

Replace the contents of `terraform/envs/lab-ephemeral/providers.tf` with:

```hcl
provider "azurerm" {
  features {
    storage {
      data_plane_available = false
    }
  }

  subscription_id = var.subscription_id
}
```

**Why this matters (read it twice):** an `azurerm_storage_account` normally also makes **data-plane** calls (queue and static-website properties) on create and on every refresh. With public access disabled, a GitHub runner or your PC is outside the private network, so that call gets `403 AuthorizationFailure`. That would fail the nightly `plan -destroy` too, and then **the sweeper never runs and the lab keeps billing**. `data_plane_available = false` tells the provider to skip those calls; we use neither feature. This change **must be on `main` before the storage account is applied**, which is why it is in the same PR.

If `terraform validate` rejects the `storage` block, your pinned provider is older than the docs I read; tell me the exact error before changing anything else.

## Step B.3: Create `private-link.tf`

Create `terraform/envs/lab-ephemeral/private-link.tf`:

```hcl
# Private Link exercise (Week 3). Everything here is ephemeral: the private endpoint bills by the
# hour (ADR 0002), and the storage account is only useful behind it.

module "rg_pl" {
  source = "../../modules/resource-group"

  name     = "rg-lab-eph-privatelink"
  location = var.location
  tags     = module.tags.tags
}

# The contract with lab-core: these names must match what lab-core creates (see its outputs.tf).
data "azurerm_subnet" "spoke1_pe" {
  name                 = "snet-spoke1-pe"
  virtual_network_name = "vnet-spoke1"
  resource_group_name  = "rg-lab-core-net"
}

data "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = "rg-lab-core-net"
}

locals {
  # Storage account names are global: 3 to 24 characters, lowercase letters and digits only.
  # The suffix comes from the subscription ID, so the name is the same after every nightly destroy.
  pl_storage_name = "stlabpl${substr(md5(var.subscription_id), 0, 8)}"
}

resource "azurerm_storage_account" "pl" {
  name                     = "sa${var.project}labpl1"
  resource_group_name      = module.rg_pl.name
  location                 = module.rg_pl.location
  account_tier             = "Standard"
  account_replication_type = "LRS"
  account_kind             = "StorageV2"

  # The lab-baseline policy denies storage accounts without this (Week 2). It is also what makes
  # the private endpoint the ONLY way in.
  public_network_access_enabled   = false
  allow_nested_items_to_be_public = false

  tags = module.tags.tags
}

resource "azurerm_private_endpoint" "pl_blob" {
  name                = "pe-${module.storage_pl.name}-blob"
  location            = module.rg_pl.location
  resource_group_name = module.rg_pl.name
  subnet_id           = data.azurerm_subnet.spoke1_pe.id
  tags                = module.tags.tags

  private_service_connection {
    name                           = "psc-blob"
    private_connection_resource_id = azurerm_storage_account.pl.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  # The zone group registers the A record in the private zone when the endpoint is created,
  # and removes it when the endpoint is destroyed.
  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [data.azurerm_private_dns_zone.blob.id]
  }
}
```

**Argument notes:**

- `module "rg_pl"`: the `resource-group` module **refuses to plan without a valid `lifecycle` tag**, and `module.tags.tags` (already in `main.tf`) gives it `ephemeral`. That is Week 2's guard doing its job on a new group.
- The two `data` blocks find lab-core's subnet and zone **by name**. If you rename them in `lab-core`, this plan breaks loudly. That is the contract.
- `md5(var.subscription_id)` is a stable, non-secret suffix, so the account name is the same after every nightly destroy and your notes stay valid. The result is 15 characters, lowercase letters and digits.
- `public_network_access_enabled = false` is what `lab-baseline` requires. `allow_nested_items_to_be_public = false` also closes anonymous blob access, belt and braces.
- `subresource_names = ["blob"]`: a PE maps to **one** sub-resource. File, queue and table each need their own PE **and their own zone** (`privatelink.file...`, and so on).
- `is_manual_connection = false`: the connection is approved automatically because you own both sides. With `true` it waits for someone to approve it (that is exactly Break 3's state).
- `private_dns_zone_group`: this is what writes the A record.

Append two outputs to `terraform/envs/lab-ephemeral/outputs.tf`:

```hcl
output "private_link_storage_account" {
  description = "Name of the storage account that sits behind the private endpoint."
  value       = azurerm_storage_account.pl.name
}

output "private_endpoint_ip" {
  description = "Private IP of the blob private endpoint."
  value       = azurerm_private_endpoint.pl_blob.private_service_connection[0].private_ip_address
}
```

## Step B.4: Check, PR, merge

```powershell
.\scripts\Invoke-LabChecks.ps1 -Validate
```

**You should see:** a clean fmt, clean actionlint, three valid configurations, and a status of:

```text
 M terraform/envs/lab-ephemeral/outputs.tf
 M terraform/envs/lab-ephemeral/providers.tf
?? terraform/envs/lab-ephemeral/private-link.tf
```

```powershell
git add terraform/envs/lab-ephemeral
git status
git commit -m "lab-ephemeral: storage account behind a private endpoint (public access off)"
git push -u origin week3/ephemeral-private-link
gh pr create --fill
gh pr checks --watch
```

**You should see in the `lab-ephemeral` plan:** the 3 new resources (resource group, storage account, private endpoint). If the lab is destroyed, which is normal, the plan also lists the 4 Week 2 VM resources, so `Plan: 7 to add`. If the VM is up it is `3 to add`. If the plan fails with *subnet not found* or *private DNS zone not found*, Part A is not merged and applied yet: finish it first.

```powershell
gh pr merge --squash --delete-branch
git switch main
git pull
```

Merging does **not** apply `lab-ephemeral`. That is the point of the button.

## Step B.5: Keep the lab up through Wednesday night, then press the button

```powershell
gh variable set LAB_KEEP_UNTIL --body "2026-12-03"
gh workflow run terraform-lab-dispatch.yml --ref main -f action=apply
gh run watch
```

(`--ref main` matters: the OIDC trust only accepts `main` and pull requests.)

**You should see:** the run finish green after a few minutes, applying 7 resources if the lab was destroyed.

## Step B.6: Verify from Azure's side

```powershell
$acct = az storage account list --resource-group rg-lab-eph-privatelink --query "[0].name" -o tsv
$acct
$sa = az storage account show --resource-group rg-lab-eph-privatelink --name $acct --query id -o tsv
az storage account show --resource-group rg-lab-eph-privatelink --name $acct --query "{public:publicNetworkAccess, https:enableHttpsTrafficOnly}" -o json
az network private-endpoint-connection list --id $sa -o table
az network private-dns record-set a list --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net -o table
```

**You should see:**

- An account name like `stlabpl1a2b3c4d`.
- `public: Disabled` and `https: true`.
- One private endpoint connection with status **Approved**.
- One A record named after the account, with the PE's private IP (very likely `10.61.2.4`: Azure reserves the first four addresses of every subnet).

**Why the A record is the interesting part:** you never wrote it. The zone group did, in the **permanent** zone, for an **ephemeral** endpoint. Tomorrow morning, after the nightly destroy, that record must be gone again (Step E.3 checks it).

## Step B.7: Prove it from the spoke VM

The script `scripts/vm/dns-check.sh` runs **on the VM**. `az vm run-command` sends it there and returns the output. It takes the account name as its only argument.

```powershell
$r = az vm run-command invoke --resource-group rg-lab-eph-compute --name vm-spoke1-test --command-id RunShellScript --scripts "@scripts/vm/dns-check.sh" --parameters $acct -o json | ConvertFrom-Json
$r.value[0].message
```

(If the VM is stopped, `az vm start --resource-group rg-lab-eph-compute --name vm-spoke1-test` first; it auto-shuts down at 21:00 Eastern. Run-command takes 20 to 40 seconds and only runs one at a time.)

**You should see, section by section:**

1. **Resolver:** `168.63.129.16` (Azure's DNS, the same address in every VNet).
2. **Name resolution:** the name `<acct>.blob.core.windows.net` with a canonical name of `<acct>.privatelink.blob.core.windows.net`, and an address in `10.61.2.x`. If `nslookup` is not installed on the image (likely, and you cannot install it: no internet route), the script uses Python to show the same facts.
3. **TCP 443:** `open`.
4. **HTTPS:** `http_code=403 remote_ip=10.61.2.x` plus a small XML error body. **A 403 or 409 is good news here**: you sent no credentials, the storage service answered, and the `remote_ip` proves it came over the **private** address.

**Save this output.** It is your "known good", and Thursday's breaks are diagnosed by comparing against it.

Now the same name, asked from your PC:

```powershell
nslookup "$acct.blob.core.windows.net"
curl.exe -sS -m 8 -o NUL -w "http_code=%{http_code} remote_ip=%{remote_ip}\n" "https://$acct.blob.core.windows.net/?comp=list"
```

**You should see:** a **public** address (not `10.x`), and an HTTP error from the service (the account refuses the public path: `AuthorizationFailure` / 403), or a connection problem on a restricted network. **Same name, two answers, depending on who asks.** That is split-horizon DNS, and it is the whole mechanism.

## Step B.8: Policy proof (core, 10 min)

The policy that forced `public_network_access_enabled = false` is still on. Prove it, in the group Terraform just made:

```powershell
$n = "stlabdeny" + (Get-Random -Maximum 99999)
az storage account create --name $n --resource-group rg-lab-eph-privatelink --location eastus --sku Standard_LRS --public-network-access Enabled
```

**You should see:** `RequestDisallowedByPolicy`, naming the `lab-baseline` assignment and your message: *Lab baseline: ... storage accounts must disable public network access and require HTTPS.* If the account **is** created, delete it (`az storage account delete --name $n --resource-group rg-lab-eph-privatelink --yes`) and check `enforcementMode` and the Week 2 propagation note.

Then read compliance for the new account (10 to 15 minutes after the apply, so do it at the end of the session):

```powershell
az policy state trigger-scan --no-wait
az policy state list --filter "complianceState eq 'NonCompliant'" --query "[].{resource:resourceId, assignment:policyAssignmentName}" -o table
```

**You should see:** nothing from `lab-baseline` for `rg-lab-eph-privatelink`. The state account shows as **Exempt**, not non-compliant. Ignore Defender `SecurityCenterBuiltIn` rows and the NIST audit's noise.

## Step B.9: Policy at scale: how this looks in an enterprise (10 min reading, core)

You asked how to group policies "in a more enterprise-like manner". Your lab already does the core pattern; here is what changes at scale:

| Your lab | In an enterprise |
|---|---|
| Assignments at **subscription** scope | Assignments at a **management group**, so every new subscription inherits them |
| One small custom initiative (`lab-baseline`, 4 members) | One initiative per **purpose**: a regulatory baseline (a built-in such as NIST 800-53), an org baseline (tags, locations, public access), a service-specific one (storage, networking) |
| One definition, an `effect` parameter, `enforce` on or off | The same, but the effect is flipped **Audit to Deny per environment** through assignment parameters, never by editing the definition |
| One exemption with an expiry | Exemptions with an **owner, a ticket and an expiry**, reported on a schedule (your `policy-compliance` workflow is the seed of that) |
| `DeployIfNotExists` not built yet (G2) | DINE and Modify with a managed identity and the **least role that works**, plus remediation tasks for existing resources |
| Terraform in one repo | Policy as code in a repo with its own pipeline, tested in a **sandbox management group** before it reaches production |

At work, check which **regulatory compliance built-in initiatives** exist for your cloud and impact level, and which of them your organization already assigns, before writing custom policy. Which are available differs by cloud, so verify rather than assume.

---

# Part C: Break it on purpose (Thu, core, ~60 min)

**Goal:** the same symptom (`cannot reach the storage account`) from three different causes. You will break each layer, read the evidence, fix it, and write down what you saw in `docs/runbooks/cant-reach-x.md`.

**Rules:**

- Everything here happens to **lab-core's zone** or the **ephemeral PE**. Fix each break **before** starting the next.
- **Never leave a break in place overnight.** The zone and links are permanent: a deleted link stays deleted until you fix it.
- Keep the Part B "known good" output next to you.

## Step C.1: Start the VM and define a helper

```powershell
az vm start --resource-group rg-lab-eph-compute --name vm-spoke1-test
$acct = az storage account list --resource-group rg-lab-eph-privatelink --query "[0].name" -o tsv
function Test-Vm {
    $r = az vm run-command invoke --resource-group rg-lab-eph-compute --name vm-spoke1-test --command-id RunShellScript --scripts "@scripts/vm/dns-check.sh" --parameters $acct -o json | ConvertFrom-Json
    $r.value[0].message
}
Test-Vm
```

**You should see:** the same four sections as Step B.7 (address `10.61.2.x`, TCP `open`, `http_code=403 remote_ip=10.61.2.x`). This is your **baseline**.

(`Test-Vm` only lives in this PowerShell window. If you open a new one, paste it again.)

## Break 1: the VNet link disappears

**Predict first, in writing:** "If the spoke VNet is no longer linked to the zone, the name will resolve to ___ and the connection will ___."

```powershell
az network private-dns link vnet delete --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net --name link-spoke1 --yes
Test-Vm
```

**You should see:**

- The canonical name is **still** `<acct>.privatelink.blob.core.windows.net`. Public DNS still sends you there.
- But the address is now a **public** IP, because with no linked zone Azure DNS falls through to the public answer.
- TCP 443 `closed or timed out`, and curl a timeout (`http_code=000`). **The VM has no internet route, so a public IP does not give you an error, it gives you silence.** That is the signature: *right name, wrong IP, timeout*.

If the result still shows `10.61.2.x`, the resolver cached it: on the VM run `resolvectl flush-caches` (wrap it in `az vm run-command invoke ... --scripts "resolvectl flush-caches"`) and try again, or wait a minute.

**Fix it the Terraform way.** The link is managed by `lab-core`, so Terraform should notice. From the repo root:

```powershell
cd terraform/envs/lab-core
$env:TF_VAR_subscription_id = az account show --query id -o tsv
terraform init "-backend-config=backend.hcl"
terraform plan
```

(You used these same commands in Weeks 1 and 2. If `backend.hcl` is missing, copy the values from the working-copy file you used then.)

**You should see:** `Plan: 1 to add` for `azurerm_private_dns_zone_virtual_network_link.blob["spoke1"]`. **That is drift detection.** Apply it and go back:

```powershell
terraform apply
cd ../../..
Test-Vm
```

**You should see:** the baseline again. Note: Terraform recreates the link, so it takes a minute to propagate.

**Lesson:** DNS answers can be *valid and wrong*. Name resolution "working" does not mean it resolved to the right place. Always look at the IP.

## Break 2: the A record disappears

**Predict:** "With the link intact but no record in the zone, the name will resolve to ___."

```powershell
az network private-dns record-set a delete --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net --name $acct --yes
Test-Vm
```

**You should see:** **NXDOMAIN** / "cannot resolve" (the Python fallback prints that wording). A linked zone is **authoritative**: Azure will not fall back to the public IP when the zone says the name doesn't exist. Compare with Break 1: that one was *wrong IP*, this one is *no IP*.

**Fix it by hand** (this is what you would do in an incident; the proper fix is to re-create the endpoint's DNS config):

```powershell
$ip = az network private-endpoint show --resource-group rg-lab-eph-privatelink --name "pe-$acct-blob" --query "customDnsConfigs[0].ipAddresses[0]" -o tsv
$ip
az network private-dns record-set a add-record --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net --record-set-name $acct --ipv4-address $ip
Test-Vm
```

**You should see:** the baseline.

**Notice:** that record is now one you made by hand, not the zone group. After the nightly destroy, Terraform removes the PE and the zone group removes **its** record; a hand-made one may stay behind. Step E.3 checks for leftovers, and the cleanup is `az network private-dns record-set a delete`.

(If `add-record` complains about the argument name in your CLI version, run `az network private-dns record-set a add-record -h` and use the IP argument it lists.)

## Break 3: the endpoint connection is rejected

**Predict:** "DNS will be ___ but the connection will ___."

```powershell
$sa = az storage account show --resource-group rg-lab-eph-privatelink --name $acct --query id -o tsv
$pec = az network private-endpoint-connection list --id $sa --query "[0].id" -o tsv
az network private-endpoint-connection reject --id $pec --description "week3 break 3"
Test-Vm
```

**You should see:** DNS **still resolves to `10.61.2.x`** (the record and link are fine), but TCP/HTTPS fail or time out. The connection state, which **lives on the storage account, not on the endpoint**, says `Rejected`.

```powershell
az network private-endpoint-connection show --id $pec --query "properties.privateLinkServiceConnectionState" -o json
```

**Fix:**

```powershell
az network private-endpoint-connection approve --id $pec --description "fixed"
Test-Vm
```

**Lesson:** the **owner of the service** approves connections. In a real organization the team that owns the PE and the team that owns the storage account are often different, and this is the state that leaves one waiting for the other.

## Step C.2: Fill in the runbook

Open `docs/runbooks/cant-reach-x.md`, find the **Week 3 break/fix log** table, and fill the three rows: what you predicted, what you saw, and which check in the runbook would have found it fastest. Write what **you** saw, not what I said you would.

## Step C.3: Add the routing question (5 min, writing only)

In your LEARNING.md notes, answer in two sentences each:

- Why did Break 1 time out instead of returning an error?
- Why did Break 3 resolve fine but not connect?

---

# Part D: Habits: formatting without pain (Thu, core, ~15 min)

You asked whether **CI could auto-fix** `terraform fmt`. It can be done, but I would not.

| Option | Verdict |
|---|---|
| CI step that runs `terraform fmt` and pushes a commit | **No.** Commits pushed by `GITHUB_TOKEN` do not trigger new workflow runs, so the checks on your PR would not re-run on the fixed code. It also rewrites your commits behind your back. |
| CI that **fails** on bad formatting (what you have) | **Keep.** It is a safety net and costs seconds. |
| **Format on save in VS Code** | **Do this.** The problem is gone before it reaches git. |
| `Invoke-LabChecks.ps1` before each commit | **Keep.** It runs fmt, actionlint and optional validate. |
| A git pre-commit hook | Optional. Below. |

## Step D.1: Format on save

In VS Code open **Settings (JSON)** (`Ctrl+Shift+P`, "Preferences: Open User Settings (JSON)") and add (merging with what is there, mind the commas):

```json
"[terraform]": {
    "editor.defaultFormatter": "hashicorp.terraform",
    "editor.formatOnSave": true
},
"[terraform-vars]": {
    "editor.defaultFormatter": "hashicorp.terraform",
    "editor.formatOnSave": true
}
```

**Test it:** open any `.tf` file, add extra spaces before an `=`, save. It should snap back. If not, check the **HashiCorp Terraform** extension is installed and `terraform` is on the PATH of VS Code.

## Step D.2: Optional pre-commit hook

A hook runs before every commit and stops it when formatting is wrong. Create it **with .NET, not `Set-Content`**, so the line endings are Unix:

```powershell
$hook = "#!/bin/sh`nterraform fmt -recursive -check terraform || { echo 'terraform fmt needed: run terraform fmt -recursive terraform'; exit 1; }`n"
[IO.File]::WriteAllText("$PWD/.git/hooks/pre-commit", $hook)
```

**You should see:** nothing printed. Test by making a deliberately misaligned `.tf` change, `git add` it and `git commit`: the commit should refuse and print the message. Undo your test change afterwards.

(`.git/hooks` is not part of the repository, so the hook is yours alone. On Windows Git for Windows runs it with its bundled `sh`.)

---

# Part E: Fri: cleanup check, ADR 0003, notes (core, ~60 min)

## Step E.1: Did the nightly cleanup do its job?

`LAB_KEEP_UNTIL` is set to `2026-12-03`: that protected **Wednesday** night (the run at 04:23 UTC on 12-03). **Thursday** night's run (04:23 UTC on 12-04) is after that date, so it destroys the lab. Leave the variable alone. If you want the lab through Thursday night as well, set it to `2026-12-04` instead.

On **Friday morning**:

```powershell
gh run list --workflow lab-nightly-cleanup.yml --limit 3
```

**You should see:** the most recent run `completed` / `success`. Open it with `gh run view <id> --log` and find the line that says it destroyed (or skipped, if you extended it).

## Step E.2: Confirm what remains

```powershell
az group list --query "[].name" -o tsv
```

**You should see:** only the permanent groups (`rg-lab-core-net`, `rg-lab-core-*` as in Week 2, `rg-lab-guardrails` or whatever your guardrails created) and the Azure-managed ones (`NetworkWatcherRG`, anything `MC_*`). No `rg-lab-eph-*`.

If `rg-lab-eph-privatelink` is still there, read the cleanup run's log: the most likely causes are a failed `plan -destroy` (look for `403`) or a policy that blocked the delete.

## Step E.3: Confirm the permanent zone is clean

```powershell
az network private-dns record-set a list --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net -o table
az network private-dns link vnet list --resource-group rg-lab-core-net --zone-name privatelink.blob.core.windows.net -o table
gh variable list
```

**You should see:** **zero** A records (the zone group removed its own; delete a leftover hand-made one with `az network private-dns record-set a delete ... --name <acct> --yes`), the **two links still present**, and `LAB_KEEP_UNTIL` showing the date you set.

**Why it matters:** the zone is permanent. A stale A record is a name that points at an IP some **other** future resource may receive. That is the "dangling record" problem, same family as dangling DNS and subdomain takeover.

## Step E.4: ADR 0003: the state account (core)

The question you asked in your brief: should the Terraform **state** account get a private endpoint? Answer: **not as a Week 3 exercise.** The state account is the one resource every pipeline needs. If you break DNS or the endpoint there, `plan` and `apply` stop working everywhere **and so does the nightly cleanup**: the safety net for the whole lab. And you cannot make it ephemeral: a private endpoint for it needs a runner that is **inside the network** at 04:23 UTC, and the cleanup that would destroy that runner needs the state account to do it. That is a chicken-and-egg. So we rehearsed on a throwaway account (what you did) and write the decision down.

Create `docs/adr/0003-state-account-network-access.md` in VS Code with this skeleton and **fill in the two empty sections yourself**:

```markdown
# 0003: Network access to the Terraform state account

- Status: proposed
- Date: 2026-12-04

## Context

The state account currently has public network access enabled and is exempt from
`lab-baseline` until a date (see the exemption). GitHub-hosted runners reach it over the
public internet. Week 3 proved the private endpoint pattern on a throwaway account.

## Options

| Option | What it is | Pros | Cons |
|---|---|---|---|
| A | Extend the policy exemption | Zero work. Nothing can break. | The exemption is a debt with an expiry. Public path stays. |
| B | Private endpoint plus a self-hosted runner in the VNet | Closes the public path. Matches the work pattern. | A runner that is up at 04:23 UTC. It cannot be ephemeral: chicken-and-egg with the nightly cleanup. Costs money all month. |
| C | Keep public access but restrict by IP allowlist | Cheap. | GitHub-hosted runner IPs change. Allowlist rot. |
| D | Move state to a different backend | Out of scope. | Migration risk. |

## Decision

(You write this: which option, and why you choose it for this lab versus for work.)

## Consequences

(You write this: what you accept, what you monitor, when you revisit.)
```

## Step E.5: Fill in `LEARNING.md` (core)

Copy the template in Part G into `LEARNING.md` and fill it in **before you stop for the week**.

## Step E.6: Commit the week's docs

```powershell
.\scripts\Invoke-LabChecks.ps1
git switch -c week3/docs-and-notes
git add LEARNING.md docs
git status
git commit -m "Week 3 notes, runbook log, ADR 0003"
git push -u origin week3/docs-and-notes
gh pr create --fill
gh pr checks --watch
gh pr merge --squash --delete-branch
git switch main
git pull
```

**Check `git status` before the commit:** it should list only `LEARNING.md` and files under `docs/`. If it shows anything else (a stray `.tf` file, `.terraform`), stop and look. `.github` is **not** in this commit because nothing there changed this week; if you edit a workflow, add `.github` explicitly.

---

# Part F: Overflow (only if core is done)

## F.1: Kubernetes Drill 12 (overflow)

Do **Drill 12** from Part K if you skipped it on Monday: ConfigMap mounted as a file, Secret as an env var, and the `web-probe` CronJob.

## F.2: "Fun" deployable: `lab-pulse` (overflow, ~45 min)

You asked for something fun to deploy each week. This one is useful **and** teaches why Job, CronJob, ConfigMap and Secret exist. A CronJob that posts a message to Discord (or to ntfy on your phone) on a schedule.

| Object | What it is for | In this project |
|---|---|---|
| **ConfigMap** | Non-secret settings kept **outside the image**, so you change the config without rebuilding | The message text |
| **Secret** | The same, for values you must not commit or print | The webhook URL (it is a password: anyone with it can post as the bot) |
| **Job** | Run something **to completion once** (a migration, a backup) | `k create job --from=cronjob/...` for a manual test |
| **CronJob** | A Job **on a schedule** | The daily message |

**Create the secret without leaving it in your shell history:**

```bash
k create ns pulse
read -rsp "Webhook URL: " HOOK; echo
k -n pulse create secret generic lab-pulse --from-literal=url="$HOOK"
unset HOOK
k -n pulse create configmap lab-pulse --from-literal=msg="lab-pulse: the homelab is alive"
```

(`-s` hides what you type. For **ntfy**, use `https://ntfy.sh/<a-long-random-topic>` as the URL and subscribe to that topic in the ntfy phone app; the topic name is the password.)

Save as `pulse.yaml`:

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: lab-pulse
  namespace: pulse
spec:
  schedule: "0 13 * * *"          # 13:00 UTC, which is 08:00 Eastern (09:00 in summer)
  concurrencyPolicy: Forbid
  jobTemplate:
    spec:
      backoffLimit: 1
      template:
        spec:
          restartPolicy: Never
          containers:
            - name: curl
              image: curlimages/curl:8.10.1
              envFrom:
                - configMapRef:
                    name: lab-pulse
              env:
                - name: URL
                  valueFrom:
                    secretKeyRef:
                      name: lab-pulse
                      key: url
              command: ["sh", "-c"]
              args:
                - >
                  curl -fsS -m 10 -H "Content-Type: application/json"
                  -d "{\"content\": \"$msg\"}" "$URL"
```

(For ntfy the body is plain text, so change the `args` to `curl -fsS -m 10 -d "$msg" "$URL"`.)

```bash
k apply -f pulse.yaml
k -n pulse create job --from=cronjob/lab-pulse pulse-test
k -n pulse logs job/pulse-test
k -n pulse get job
```

**You should see:** a message in your channel, and the Job at `1/1` completions. If you get `404`, the URL was copied wrong; if it hangs, check DNS and egress (the Part K failure signatures apply).

**Use it:** change `msg`, or put the schedule on a work day. Note that cron on the cluster uses **UTC** (unless you set `spec.timeZone`).

**Dead man's switch (stretch):** instead of "I'm alive" messages, make the CronJob **ping a healthcheck URL**, and have the *service* alert you when the ping stops. Absence of a message is the alarm.

**Other ideas (pick one a week; none required):**

| Idea | Why it is useful | Teaches |
|---|---|---|
| Uptime Kuma | A dashboard of "is it up" for your Pis and services | Deployment, PVC, Ingress |
| Homepage | A launcher for everything at home | ConfigMap-driven config |
| Mealie or Vikunja | Recipes or a shared to-do list for you and your wife | Persistent storage, backups |
| WoW reminder | CronJob posts your Mythic+ weekly-reset reminder | CronJob, secrets |
| Flashcard bot | A CronJob posts one exam-style question a day (AZ-305, CCSP) | CronJob, ConfigMap with the question bank |

## F.3: Applied Skill (overflow, optional)

**Name:** Microsoft Learn Applied Skills, the Private Link and private DNS lab-style assessments. The assessment gives you a time-boxed lab environment (about 2 hours, and **you may have to wait up to 72 hours** for a lab to be provisioned after you start). Check the current assessment names on Microsoft Learn under **Credentials, Applied Skills**, and **verify the price and the availability** on the page before you start; I could not read the price page without signing in.

**How to use it:** book the lab for a Saturday, redo Part A and B from memory first, and write a one-page study guide from your Week 3 notes.

## F.4: ADR 0002 price column (overflow)

Open `docs/adr/0002-resource-lifecycle.md`. The table has a price column. Use the **Azure pricing calculator** for East US and fill in a monthly figure for each row (private endpoint, private DNS zone, storage). Write the date you looked up the numbers; prices change.

---

# Part G: Wrap-up

## Done when (core only)

- [ ] Part 0 setup PR merged (docs, scripts, comments).
- [ ] Part K drills 9, 10 and 11 done; cleanup run (`k delete ns w3`).
- [ ] Part A merged and applied: subnet, zone, two links.
- [ ] Part B merged; the apply button pressed; **private IP shown from the VM**, public IP shown from your PC.
- [ ] Policy proof: public-access storage create is **denied**.
- [ ] All three breaks done and fixed; runbook log filled in.
- [ ] Format-on-save works.
- [ ] Friday: `rg-lab-eph-privatelink` gone, zone has no A records, two links remain.
- [ ] ADR 0003 skeleton committed with **your** Decision and Consequences.
- [ ] LEARNING.md filled in; issue checklist updated.

## Update the weekly issue checklist

```powershell
.\scripts\New-LabIssues.ps1 -UpdateOnly '^Week 3 '
```

(That runs against the issues whose title starts with `Week 3 ` only. Use `-UpdateOnly` on the current week, never on a finished one.)

## `LEARNING.md` template: copy, then fill in

```markdown
## Week 3: Private Link and private DNS (2026-11-30 to 2026-12-04)

### What I built
- lab-core: ...
- lab-ephemeral: ...

### The chain, in my own words
Name -> (public CNAME) -> privatelink name -> (private zone, linked VNet) -> IP -> PE -> storage

### What broke and how I knew
| Break | Symptom | Evidence that told me | Fix |
|---|---|---|---|
| Link deleted | | | |
| A record deleted | | | |
| Connection rejected | | | |

### Kubernetes this week
- Services / DNS / Endpoints: ...
- The three failure signatures: ...

### Questions I still have
-

### At work I would check first
-

### Time spent: Mon __ Tue __ Wed __ Thu __ Fri __
```

## Answers to your Week 2 questions

- **Can CI auto-fix fmt?** Technically yes, practically no. See Part D.
- **Why Job/CronJob, ConfigMap, Secret?** See the table in F.2: they separate *what runs*, *when it runs*, *its settings*, and *its secrets*, so you change one without touching the others.
- **Enterprise policy grouping?** See Step B.9.
- **Fun deploys?** F.2 has this week's; a new one is listed each week.

## Stretch goals

- Add a private endpoint for **a second sub-resource** (`file`) and notice that it needs its own zone.
- Read how **Azure DNS Private Resolver** differs from a VNet link (inbound and outbound endpoints), and sketch where it would sit in your hub.
- Write a **KQL** or CLI one-liner that lists every private endpoint in the subscription and its connection state.

---

# Appendix A: Troubleshooting

| Symptom | Likely cause | Check |
|---|---|---|
| `terraform plan` in `lab-ephemeral`: subnet or zone *not found* | Part A not merged and applied | `az network private-dns zone list -g rg-lab-core-net` |
| Apply fails `403 AuthorizationFailure` on the storage account | `data_plane_available = false` missing | `providers.tf` on `main` |
| Apply fails `RequestDisallowedByPolicy` | A setting conflicts with `lab-baseline` | Read the error; it names the rule |
| Zone group created but no A record | Zone and PE in different clouds or wrong zone name | `private_dns_zone_group` and the zone name |
| VM resolves to a public IP | Link missing | `az network private-dns link vnet list ...` |
| VM resolves to `NXDOMAIN` | Link present, record missing | `az network private-dns record-set a list ...` |
| VM resolves to `10.61.2.x` but times out | Connection rejected or pending | `az network private-endpoint-connection list --id <storage id>` |
| `az vm run-command` says another run is in progress | One run-command at a time | Wait 1 to 2 minutes |
| `nslookup: command not found` on the VM | Minimal image, and no internet to install it | The script uses a Python fallback |
| `Invoke-LabChecks.ps1` says actionlint not found | Not installed | `winget install rhysd.actionlint`, or follow the repo's tools note |
| Cleanup run skipped | `LAB_KEEP_UNTIL` still in the future | `gh variable list` |

# Appendix B: Where to look things up

- **Microsoft Learn:** "What is a private endpoint?", "Azure Private Endpoint private DNS zone values", "Private endpoint DNS integration scenarios".
- **Terraform:** azurerm docs for `azurerm_private_endpoint`, `azurerm_private_dns_zone`, `azurerm_private_dns_zone_virtual_network_link`, and the provider `features` block.
- **Kubernetes:** `kubectl explain service.spec`, `kubectl explain cronjob.spec`, and the Services, DNS and EndpointSlices pages on kubernetes.io.

# Appendix C: Cheat card

```text
Name chain:   acct.blob.core.windows.net
              -> CNAME acct.privatelink.blob.core.windows.net
              -> A 10.61.2.x   (only if the VNet is LINKED to the zone and the A record exists)

Symptom       Meaning
-------------------------------------------------------
public IP     link missing
NXDOMAIN      link ok, record missing
10.x + hang   connection rejected / pending, or blocked path
403 from 10.x working (no credentials sent)

Kubernetes:   bad address = DNS | immediate refused = no endpoints | timeout = drop
Billing:      PE hourly = ephemeral | zone + links = permanent
Cleanup:      LAB_KEEP_UNTIL = last UTC date protected (04:23 UTC run)
```
