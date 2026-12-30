# Week 5 (Dec 22 2026): secure platform + triage agent v0

## Shipped
- private Key Vault (my own module), Foundry model deployment, AKS policy baseline, and an NSG that finally applies to private endpoints.
- Ops console: a phone page that shows the three nodes and restarts Homepage, Kuma and the sandbox app (lab-api 0.1.5).
- Live map part 1 (J8, lab-api 0.1.6): one read-only API for nodes, apps, jobs, temperatures and Kuma checks. I wrote `cronjob_state` in Python and the `map-reader` RBAC rules myself.
- Live map part 2 (J9, lab-api 0.1.8): a page that lists all of it, with problems first. I built most of it on my own.
- One-line releases (H6, lab-api 0.1.9): the version lives in one Kustomize component that `pulse`, `ops`, `map` and `triage` share. I wrote the `pulse` kustomization and the `wrong_images` check in Python.
- Live map part 3 (J10, lab-api 0.1.10): the isometric map, with planned Azure items as outlines and lines for what talks to what. My pieces: `plan_state` in Python, `cellOf` in JavaScript and three lines in `map.yaml`.
- Live map version 2 (J14, lab-api 0.1.11): every app sits on the node it runs on, and a click shows what happens if that node stops.

## Build day: what I built
- 

## Broke (and how I found it)
- the plan called for D4as_v5, but that family's quota was 0 in East US. I moved to D4as_v6
- The PR failed with "Repository access blocked" before any of my code ran. The cause was a typo in the action name (`actiions/checkout`), so GitHub looked for a different account.
- The Homepage status check for the ops app could not work, because the NetworkPolicy blocks every pod outside the `tailscale` namespace. I removed the check and kept the link.
- Live map 0.1.7 shipped with broken CSS and JS links. I found it by comparing the file names in the HTML with the files the app serves. Same kind of fault as the sandbox: a name in one place that did not match another.
- The first 0.1.9 build failed with `invalid tag "ghcr.io/wakethelight/lab-api:"`. The `versions` job read the version but had no `outputs` block, so the `image` job got an empty value. The PR was green because `image` only runs on `main`.
- pi-gw showed "unknown" on the map. `map.yaml` asked for a Kuma monitor named `pi-gw SSH`, but mine is called `pi-gw up`. I fixed the name and applied it without a release.
- The new map was blank in the preview while all 91 tests passed. I had skipped step 2.1, so the new script ran against the old HTML and stopped at the first missing element. No test runs the JavaScript, so I open the preview before a release.

## Learned
- quota and SKU availability are separate checks. `NotAvailableForSubscription` with `type: Zone` blocks only the listed zones, while `type: Location` blocks the region.
- `Reader` on a Key Vault sees the vault's settings, not its secrets. Reading a secret needs a data-plane role such as `Key Vault Secrets User`.
- `terraform plan` checks that a role assignment is valid, not that it is the right role.
- A Role only works inside its own namespace, so each namespace needs its own Role and RoleBinding. The `subjects` line says who gets access, the `namespace` says where.
- Permission to patch a Deployment is more than "restart". It can also change the image or mount any Secret in that namespace.
- An identity header is only as trustworthy as the network path to the app. Without the NetworkPolicy, any pod could pretend to be me.
- A Python function is a chain of rules: facts come in through the parentheses, the first matching `if` returns, and the last `return` catches everything else.
- To know if a job worked, compare its last success with its last start. A success from yesterday says nothing about today's run.
- All pods Ready does not mean the app answers. Three of my eight sandbox faults leave every pod Ready, so the API also asks the app itself.
- When a source goes silent, say "unknown" and show the last value with its age. I tested it by stopping Prometheus, and by stopping the API with the page open.
- All 68 tests passed with the page broken, because none of them looked at the links. After a bug, add the test that would have caught it.
- A fix inside an image needs a new version. The nodes use `IfNotPresent`, so they keep the copy they already have for a tag.
- A tag I can overwrite is not a version. Two nodes could run different code under the same name, so CI now publishes each version once. After a rollback, the fix needs a new number.
- A plain `apply.sh` now stops if it would change the lab-api version. `--release` says I mean it.
- GitHub Actions jobs share nothing by default. A value only reaches another job through `outputs` in the first and `needs` in the second, and a missing one is an empty string, not an error.
- An isometric map is a grid plus one formula: x goes right and down, y goes left and down, height goes up. Blocks at the back are drawn first.
- Settings that change more often than the code belong in a ConfigMap. I can add a line to the map without a release.
- Kustomize puts a hash of the content in the ConfigMap name, so an edit restarts the pod by itself.
- "Not connected yet" is its own state. The map must not say up or off about something it never asked.
- A Python virtual environment is a folder with its own packages. `python -m venv` creates it, including the `Activate.ps1` script, and each new terminal has to activate it again.
- kube-state-metrics turns Kubernetes facts into metrics, so Prometheus can answer "which pod is where". The map got that without any new permission.
- An empty answer is not the same as "nothing there". If Prometheus lists no pods at all, the map treats it as silence.
- Pods don't move back after `uncordon`. Kubernetes only chooses a node when a pod starts.

## My diagnosis vs the agent's

| Fault | My answer | Minutes | Agent's answer | Agent right? | Tokens in / out |
|---|---|---|---|---|---|
| healthy baseline | | | | | |
| Service `web` had the wrong selector (`web-v2`) | Selector should be `web`. Changed it back | 20 | Same as mine | Yes | 2947/162 |
| `web` Deployment pointed at the wrong ConfigMap (`web-config-v2`) | New pod was asking for a ConfigMap that does not exist. Edited the Deployment back to `web-config` | 11 | Same as mine | Yes | 3679/239 |

## Commands I looked up twice
- 

## Kubernetes this week
- Sandbox round 1, wrong Service selector: a Service finds its pods by label only. The selector said `app: web-v2`, the pods are labeled `app: web`, so the Service had no pods behind it. Nothing reports an error, because the pods themselves are fine. Compare the selector with the pod labels.
- Sandbox round 2, wrong ConfigMap: this one took longer. The new pod could not start because it mounts a ConfigMap by name, and that name did not exist. The clue is on the pod, but the fix is in the Deployment, because the Deployment is the template the pods are built from.
- Both faults were a name in one object that did not match another object. Check what refers to what: Service to pod labels, Deployment to ConfigMap.
- RollingUpdate starts the new pod before stopping the old one (Homepage). Recreate stops the old one first (Kuma), because its volume allows one writer.

## Azure study notes (AZ-700 / SC-500)
- AZ-700 practice assessment, baseline (Dec 23): 61%, target 80%. Rough section scores read off the chart: app delivery 40%, connectivity (VPN, ExpressRoute, Virtual WAN) 42%, core networking 65%, private access 67%, network security 91%.

### Pick the service first

| Clue in the question | Service |
|---|---|
| Hostnames, URL paths, certs, WAF, one region | Application Gateway |
| Only IPs and ports (SSH, RDP, SQL, UDP), SNAT | Load Balancer |
| HTTP(S), global | Front Door |
| Global, answered through DNS only | Traffic Manager |

### Application Gateway

- Order: listener, rule, backend settings, backend pool. It maps closely to a Kubernetes Ingress.
- Hostname changes (before the slash): one multi-site listener each, with its own cert.
- Path changes (after the slash): one listener with a path-based rule.
- Backend port, protocol and host header go in the backend settings. Users can hit 443 while the app listens on 8080.
- 502: check backend health first, then the probe's host header (default is `127.0.0.1`), then NSG/UDR from the gateway subnet.

### Load Balancer rules

- In, to any VM: load balancing rule.
- In, to one specific VM: inbound NAT rule (port forwarding).
- Out: outbound rule. If outbound calls fail under load, suspect SNAT port exhaustion. NAT Gateway is usually the better fix.

### DNS

- 168.63.129.16 is Azure DNS. It only works from inside a VNet, so on-prem cannot forward to it.
- Name the resolver endpoint from Azure's side. On-prem asking Azure uses the inbound endpoint. Azure asking on-prem uses the outbound endpoint plus a forwarding ruleset linked to the VNet.
- On-prem forwards the public name (`vault.azure.net`), not the `privatelink` one.
- Getting a public IP for a private endpoint: the private DNS zone is probably not linked to that VNet. Peering does not carry zone links.

### Practice questions I missed

| Question | I said | Answer |
|---|---|---|
| Private TCP 1433 across VMs in one region | Application Gateway | Internal Load Balancer (App Gateway can proxy TCP now, but it is not the default pick) |
| `/images` and `/api` to different pools | Load Balancer | Application Gateway, path-based rule |
| 502, but curl to the backend IP works | Port | Host header on the probe first, then port or NSG |
| Two hostnames on one gateway and one IP | Two backend pools, later a path-based rule | Two multi-site listeners |
| VMs fail calling an external API under load | Load balancing rule | SNAT ports, outbound rule |
| 443 across three VMs, 50002 to VM2 for SSH | Listeners and backend settings | Load balancing rule plus inbound NAT rule |

## Questions I still have
- AZ-700: VPN, ExpressRoute and Virtual WAN are still to study. They scored about 42% and carry 20-25% of the exam.

## Next week
- 
