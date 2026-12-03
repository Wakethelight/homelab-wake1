# Tailscale operator runbook (Option B): reach the lab from the phone

Written 2026-12-02. Lives next to the homepage notes in homelab-wake1 (suggested path: `docs/tailscale-operator.md`).

Personal tailnet only. Nothing here touches work systems.

## 0. What we are building

```
phone (Tailscale app)
   |  WireGuard, over the internet
   v
tailnet  ──►  proxy pod "home"  (namespace: tailscale)  ──►  Service homepage (namespace: homepage)
              proxy pod "headlamp"                       ──►  Service headlamp
              proxy pod "ops"  (later)                   ──►  Service ops-api  (Lab Console prototype)
              operator pod (creates and manages the proxy pods)
```

- You install **one operator** in the K3s cluster.
- For each app you add a small **Ingress** with `ingressClassName: tailscale`. The operator then starts a proxy pod that joins
  your tailnet as its own device and serves `https://<name>.<tailnet>.ts.net` with a real certificate.
- Traefik and `*.lab.internal` stay exactly as they are. Tailscale is a second front door.
- No subnet router, no dnsmasq, no split DNS, nothing to configure on the phone except the Tailscale app.

## 1. Concepts, in Azure terms

| Tailscale thing | Closest Azure idea | What it is |
|---|---|---|
| **Tailnet** | A VNet that spans all your devices | Your private network. Every device and proxy pod is a node in it. |
| **ACL policy file** | NSG rules + role assignments in one JSON file | Who can reach what, and who is allowed to own which tags. |
| **Tag** (`tag:k8s`) | ASG / resource tag used in rules | A label on a machine that is not a person. Rules are written against tags. |
| **tagOwners** | "Who can assign this role" | Which identity may put a tag on a device. |
| **OAuth client** | App registration / service principal with limited API permissions | A client ID + secret the operator uses to call the Tailscale API. It can only do what its scopes and tags allow. |
| **MagicDNS** | Private DNS zone that maintains itself | Gives each device a name like `home.tail1234.ts.net`. |
| **HTTPS certificates** | Managed certificate | Lets Tailscale get a Let's Encrypt cert per device name. Required for Ingress. |

What the OAuth client is for: the operator has to create new tailnet devices (the proxy pods) and give them auth keys. It does that by
calling the Tailscale API. The OAuth client is the credential it uses, and you limit it to "can manage devices tagged
`tag:k8s-operator` and nothing else". It is not your login and cannot see your account settings.

## 2. Before you start

- Tailscale installed and signed in on your PC and phone (phone is done).
- `kubectl` working from your PC against the K3s cluster (it already does since Week 0).
- Helm 3 on the same PC (`winget install Helm.Helm`, then reopen the terminal, check `helm version`).
- Time: about 30 min for Parts 3 and 4, 20 min per extra app.

## 3. Part A: Tailscale admin console (browser, one time)

Open https://login.tailscale.com/admin and sign in with the same account the phone uses.
Menu names move around between releases. The Tailscale install page is the source of truth if something below doesn't match:
https://tailscale.com/docs/kubernetes-operator/install-operator

### A1. Find your tailnet name and turn on MagicDNS

1. Go to **DNS**.
2. Note the **tailnet name** (looks like `tail1a2b3c.ts.net`). You will use it in URLs. You can rename it on this page to something friendlier.
3. Make sure **MagicDNS** is enabled.

### A2. Turn on HTTPS certificates

1. Still on **DNS**, find **HTTPS Certificates** and click **Enable HTTPS**.
2. Ingress resources only work over HTTPS, so this is mandatory.
3. Privacy note: certificates are issued through Let's Encrypt, so the hostnames you use (`home`, `headlamp`) end up in public certificate
   transparency logs. Use plain names and nothing that describes your environment.

### A3. Create the tags in the ACL policy

1. Go to **Access controls**.
2. In the policy file, add this inside the top-level JSON object (if `tagOwners` already exists, add the two lines to it).
   Mind the commas:
```json
"tagOwners": {
  "tag:k8s-operator": [],
  "tag:k8s": ["tag:k8s-operator"],
}
```
3. Click **Save**.

Meaning: `tag:k8s-operator` is the label for the operator itself. `tag:k8s` is the label for the proxy pods. `tag:k8s-operator`
is allowed to assign `tag:k8s`, and the empty list on the first line means only you (as admin) can assign `tag:k8s-operator`.

### A4. Create the OAuth client

1. Go to **Settings -> Trust credentials** (direct link: https://login.tailscale.com/admin/settings/trust-credentials).
2. Click **+ Credential** and choose **OAuth**.
3. Description: `lab-k8s-operator`.
4. Scopes: set **Write** on each of these, and for each one choose the tag `tag:k8s-operator`:
   - **Devices -> Core**
   - **Keys -> Auth Keys**
   - **General -> Services** (listed on the current install page; if your console does not offer it, the first two are the long-standing requirement)
5. Click **Generate**.
6. Copy the **client ID** and **client secret** right away. **The secret is shown only once.** Put both in your password manager.
   Never put them in the repo, in a chat, or in a screenshot.

If the operator later fails to join, 90% of the time it is a missing scope or a missing tag on one of these scopes.

### A5. Access rules (check, don't change yet)

New tailnets ship with a permissive default that lets every device reach every other device. If you have never edited the policy, you are done:
your phone can already reach the proxy pods. If you did edit it, make sure your user (or phone) is allowed to reach `tag:k8s`
on port 443. We tighten this in Part 7.

## 4. Part B: Install the operator (from your PC)

Keep the secrets out of files and out of your shell history where you can. In PowerShell:

```powershell
$env:TS_CLIENT_ID     = "paste-client-id"
$env:TS_CLIENT_SECRET = "paste-client-secret"

helm repo add tailscale https://pkgs.tailscale.com/helmcharts
helm repo update

helm upgrade --install tailscale-operator tailscale/tailscale-operator `
  --namespace tailscale --create-namespace `
  --set-string oauth.clientId=$env:TS_CLIENT_ID `
  --set-string oauth.clientSecret=$env:TS_CLIENT_SECRET `
  --wait

Remove-Item Env:TS_CLIENT_ID, Env:TS_CLIENT_SECRET
```

Verify:

```bash
kubectl -n tailscale get pods                  # operator-... should be Running (first start can take a few minutes on a Pi: image download)
kubectl -n tailscale logs deploy/operator --tail=30
```

Then check the browser: **Machines** in the admin console should list `tailscale-operator` with the `tag:k8s-operator` tag.

Learning notes while you are here (this doubles as early Helm consumer practice for Weeks 6 and 7):
- `helm list -n tailscale` shows the release; `helm get values tailscale-operator -n tailscale` shows what you set. Helm stores the release,
  including the secret value, as a Secret in the cluster, so treat that namespace as sensitive.
- Pin the chart version in your notes: `helm list -n tailscale` shows it. Use `--version X.Y.Z` on future upgrades.
- Look at what it created: `kubectl get crd | grep tailscale`, `kubectl -n tailscale get all`, `kubectl get clusterrole | grep tailscale`.
  The Role/ClusterRole names are worth reading as RBAC practice.

Firewall check (pi-gw is your gateway): the nodes need outbound HTTPS (443) to the internet to reach Tailscale's control servers and relays.
They already pull images and talk to GitHub, so this almost certainly works. Direct peer-to-peer connections also want outbound UDP,
but if blocked, traffic simply uses Tailscale relays over 443, only slower.

## 5. Part C: Expose homepage

### C1. Add the Ingress

New file `homepage/homepage-ts-ingress.yaml`:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: homepage-ts
  namespace: homepage
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: homepage
      port:
        number: 3000
  tls:
    - hosts:
        - home
```

`tls.hosts` sets the device name. Only the first label is used, so `home` becomes `home.<tailnet>.ts.net`.

Add it to `kustomization.yaml` under `resources:`:

```yaml
resources:
  - homepage.yaml
  - config.yaml
  - homepage-ts-ingress.yaml
```

### C2. Allow the new hostname in homepage

Homepage rejects hostnames it was not told about. In `homepage.yaml`, change the env var to a comma-separated list:

```yaml
            - name: HOMEPAGE_ALLOWED_HOSTS
              value: home.lab.internal,home.<your-tailnet>.ts.net
```

### C3. Apply and verify

```bash
./apply.sh
kubectl -n homepage get ingress                  # the tailscale one shows ADDRESS home.<tailnet>.ts.net after a minute or two
kubectl -n tailscale get pods                    # a new ts-homepage-ts-... pod appears (the proxy)
```

In the admin console **Machines** you should see a device named `home` tagged `tag:k8s`.

### C4. Test (in this order)

1. PC with Tailscale on: open `https://home.<your-tailnet>.ts.net`. The first load can take 10 to 30 seconds while the certificate is issued.
2. Phone on Wi-Fi: same URL.
3. **Phone with Wi-Fi off (cellular only)**: same URL. This is the real test.

## 6. Part D: Headlamp through the same door

Deploy Headlamp as in the plan (Helm chart or manifests; see `lab-next-steps-plan.md`, Part 2), but skip its Traefik ingress and
create a Tailscale one instead:

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: headlamp-ts
  namespace: headlamp
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: headlamp          # check: kubectl -n headlamp get svc
      port:
        number: 80            # check the port in the same output
  tls:
    - hosts:
        - headlamp
```

Then update the homepage `services.yaml` card to point `href` at `https://headlamp.<tailnet>.ts.net`.
Keep `siteMonitor` on the in-cluster service address so the status dot does not depend on Tailscale.

Login tokens: use a ServiceAccount bound to the `edit` ClusterRole, short duration (`--duration=24h`), never cluster-admin.
That matches the read-mostly RBAC rule in your Lab Console plan.

## 7. Part E: Lock down who can reach it

After everything works, tighten the ACL so only your own user devices can reach the proxy pods, and the proxy pods can reach nothing in your tailnet.
Policy syntax depends on whether your file uses `acls` or the newer `grants`, so look at what is already in **Access controls** and follow that style.
The intent in plain language:

- Allow: your user's devices -> `tag:k8s` on port 443
- Deny everything else by default (anything not listed is denied once you remove the allow-all rule)
- Do not allow `tag:k8s` -> your personal devices

Use **Access controls -> Preview rules** (or the policy tests section) to check that your phone can reach `tag:k8s:443`
and that `tag:k8s` cannot reach your phone, before saving. Same habit as testing an NSG change.

## 8. How this fits the 14-week plan

| Plan item | How this connects |
|---|---|
| **Now (Week 3)** | Side quest, not a replacement for the Private Link / private DNS work. Time-box it: Parts A and B in one sitting, C on another day. Count it toward Friday integration time. |
| **Weeks 6 to 7 (Helm)** | The operator install is real Helm consumer practice: repo add, `helm show values`, `upgrade --install`, `helm get values`, pinned versions. Write it up in LEARNING.md before you reach Week 6 and it is a head start. |
| **Weeks 8 to 10 (Lab Console)** | Your ops API idea is the early prototype of the Lab Console (FastAPI, Console tab, buttons that act on the cluster). The Tailscale Ingress is the way the phone reaches it. See Part 9. |
| **Week 5 (Gatekeeper, NetworkPolicy)** | The NetworkPolicy suggestion in Part 9 is direct practice. |
| **Week 14 (Arc, Flux GitOps)** | Later you can replace "press a button to restart" with "press a button to reconcile". |
| **CKA** | Ingress classes, RBAC, ServiceAccounts, Secrets, StatefulSets (proxy pods), CRDs all show up here. |

Suggested LEARNING.md entries: the OAuth client / tag model (Azure analogies above), "why Ingress needs HTTPS and MagicDNS",
what lives in the `tailscale` namespace and why a proxy pod exists per Ingress.

## 9. Change to the earlier ops API plan

The earlier plan ran the API on pi-gw as a systemd service, because `tailscale serve` was the only trustworthy source of the
identity header. Option B changes that, and the in-cluster version matches your Lab Console design better:

- The Tailscale Ingress proxy **injects caller identity headers** into requests, so an in-cluster app can see who is calling.
  Confirm the exact header names on the Ingress page of the Tailscale docs before coding against them.
- Run the app in the cluster, expose it with a Tailscale Ingress, and let the app read the identity header.
- **Spoofing risk:** any pod inside the cluster can call the Service directly and send a fake header.
  Fix with a NetworkPolicy on the app's namespace that only allows ingress from the `tailscale` namespace (pods labeled as the proxy).
  Test it from a throwaway pod: the call must time out. This is the same technique you practiced in Week 0.
- RBAC follows your Lab Console rule: read-only ClusterRole cluster-wide, write access only in the `sandbox` namespace, never cluster-admin.
  Decision for later: "redeploy homepage" needs patch access in the `homepage` namespace. Either grant a Role there for the deployment
  only, or move homepage's workload into a namespace you deliberately mark as the app-ops namespace.
- Node reboot is still outside the Kubernetes API. Keep the restricted-SSH-key approach from the plan (forced command, one command only),
  stored as a Secret, and build it last.

## 10. Troubleshooting

| Symptom | Check |
|---|---|
| Operator pod `CrashLoopBackOff` or never appears in Machines | `kubectl -n tailscale logs deploy/operator`. Look for 401/403. Cause is almost always a missing scope or a missing `tag:k8s-operator` on one of the OAuth scopes (A4), or the tags missing from the ACL (A3). |
| New OAuth client created but still failing | Re-run the Helm install with the new values; the old key is cached in the pod's state. |
| Ingress `ADDRESS` stays empty | `kubectl -n tailscale get pods` for the `ts-...` proxy pod; `kubectl -n tailscale logs <pod>`. Check HTTPS and MagicDNS are enabled (A1, A2). |
| Browser shows a TLS or certificate error | Wait a minute and retry. If persistent, HTTPS is not enabled (A2), or the name in the URL does not match the `tls.hosts` value. |
| Homepage says "Host validation failed" | `HOMEPAGE_ALLOWED_HOSTS` does not include the new ts.net name (C2). |
| Page loads on PC but not on phone | Is the phone's Tailscale on, signed into the same tailnet, and does the ACL allow it (A5, Part 7)? |
| Proxy pod `Pending` | `kubectl -n tailscale describe pod ...` for resource or scheduling messages. |
| Everything worked, then stopped after a reboot | Give the operator a few minutes. Check `kubectl -n tailscale get pods` and logs. |
| Slow or relayed connections | Normal if outbound UDP is blocked on pi-gw; traffic uses relays over 443. |

## 11. Rollback

```bash
kubectl delete ingress homepage-ts -n homepage          # removes the proxy pod and the device from the tailnet
helm uninstall tailscale-operator -n tailscale          # removes the operator
kubectl delete namespace tailscale                      # cleans leftovers
```

Then, in the admin console, delete the OAuth client from Trust credentials and remove any leftover offline devices under Machines.
Your Traefik ingress and `*.lab.internal` access are not affected by any of this.

## 12. Done when

- `tailscale-operator` is listed in Machines with `tag:k8s-operator`
- `https://home.<tailnet>.ts.net` loads on the phone over cellular with a valid certificate
- Headlamp is reachable the same way
- ACL tested so only your own devices reach `tag:k8s`
- LEARNING.md has the notes from Part 8
