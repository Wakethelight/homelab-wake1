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

### Useful commands
```bash
kubectl kustomize .                         # preview rendered YAML
kubectl apply -k .
helm list -A
helm get values <release> -n <ns>
helm show values <repo>/<chart>             # read before writing a values file
kubectl -n <ns> describe pod <pod>          # Events at the bottom explain most failures
kubectl -n headlamp create token <sa> --duration=24h
```

### Security notes
- Admin token and OAuth secret stay out of the repo, chats and screenshots. Entered with `read -rs` so they never hit shell history.
- Headlamp admin is cluster-admin by choice (test lab). The Tailscale ACL is the real protection, so the ACL lockdown matters.
- The Secret manifest for a permanent token contains no secret value, so it is safe to commit. The token is created in the cluster.

### Ties to the 14-week plan
- **Helm (Weeks 6-7):** early consumer practice with `repo add`, `show values`, `upgrade --install`, pinned versions.
- **Lab Console (Weeks 8-10):** the ops/Lab Console app can run in-cluster behind a Tailscale Ingress, using the identity header, with a NetworkPolicy so only the proxy can reach it.
- **Week 4 (Entra ID RBAC) / Week 5 (NetworkPolicy):** OIDC login for Headlamp and the NetworkPolicy above are good follow-ups.

### Open items
- [ ] Confirm the stale operator in `default` is gone
- [ ] Tighten the Tailscale ACL so only my devices reach `tag:k8s`, and test it
- [ ] Update the homepage Headlamp card to the ts.net URL
- [ ] Split homepage config into `config/*.yaml` with a generated ConfigMap
- [ ] Permanent Headlamp token Secret, or a "get token" button in the Lab Console
- [ ] Ops API / Lab Console prototype (restart and redeploy from the phone)
