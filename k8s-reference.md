# Kubernetes reference

Keep this open in a tab during Monday drills.

## The exam and the docs

- During the CKA you can use one browser tab for the official documentation. The exact list of allowed sites is in the Linux Foundation's candidate handbook. Check it before exam day, since it changes.
- **Practice the way the exam works:** answer from `kubernetes.io/docs` only. Use its search box, find the example, copy the YAML, edit it.
- From the terminal, these work offline:
  - `kubectl explain <thing>` for fields, for example `k explain pod.spec.containers.resources`.
  - `k <verb> -h` for examples, for example `k create deploy -h`.

## Pages to bookmark

Most CKA tasks start from one of these.

| Topic | Page | Use it for |
|---|---|---|
| kubectl Quick Reference | https://kubernetes.io/docs/reference/kubectl/quick-reference/ | Commands, `--sort-by`, jsonpath |
| Services | https://kubernetes.io/docs/concepts/services-networking/service/ | Service types, ports, selectors |
| DNS for Services and Pods | https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/ | What names resolve, and where |
| Network Policies | https://kubernetes.io/docs/concepts/services-networking/network-policies/ | "Default policies": deny-all YAML to copy |
| Ingress | https://kubernetes.io/docs/concepts/services-networking/ingress/ | Ingress rules and TLS |
| Gateway API | https://kubernetes.io/docs/concepts/services-networking/gateway/ | The newer way to route traffic in |
| Resources (requests/limits) | https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/ | Units, how limits behave |
| Assigning Pods to Nodes | https://kubernetes.io/docs/concepts/scheduling-eviction/assign-pod-node/ | nodeSelector, node affinity |
| Taints and Tolerations | https://kubernetes.io/docs/concepts/scheduling-eviction/taint-and-toleration/ | Keeping pods off or on nodes |
| Topology Spread Constraints | https://kubernetes.io/docs/concepts/scheduling-eviction/topology-spread-constraints/ | Your Week 0 lesson, `nodeTaintsPolicy` |
| Safely Drain a Node | https://kubernetes.io/docs/tasks/administer-cluster/safely-drain-node/ | Drain, PodDisruptionBudgets |
| RBAC | https://kubernetes.io/docs/reference/access-authn-authz/rbac/ | Role, ClusterRole, bindings |
| Persistent Volumes | https://kubernetes.io/docs/concepts/storage/persistent-volumes/ | PV, PVC, access modes |
| Configure a Pod to use a PV | https://kubernetes.io/docs/tasks/configure-pod-container/configure-persistent-volume-storage/ | Ready-made PV + PVC + Pod YAML |
| etcd backup and restore | https://kubernetes.io/docs/tasks/administer-cluster/configure-upgrade-etcd/ | `etcdctl snapshot save/restore` |
| kubeadm upgrade | https://kubernetes.io/docs/tasks/administer-cluster/kubeadm/kubeadm-upgrade/ | Control plane, then node upgrades |
| Debug Pods | https://kubernetes.io/docs/tasks/debug/debug-application/debug-pods/ | Pending, CrashLoopBackOff, etc. |
| Debug Services | https://kubernetes.io/docs/tasks/debug/debug-application/debug-service/ | "My Service doesn't work" checklist |

## Study sources

- **CKA curriculum** (domains and weights): https://github.com/cncf/curriculum. Check which topics carry the most weight; troubleshooting has historically been the biggest.
- **killer.sh:** the exam voucher includes two sessions. Save them for Weeks 9 and 10.
- **Killercoda:** free browser-based CKA scenarios (https://killercoda.com), good for extra drills.
- **KodeKloud:** you've done the course, so use its mock exams in Weeks 8-10.

## Your kit on pi-node1

| Shortcut | Means |
|---|---|
| `k` | `kubectl` |
| `$do` | `--dry-run=client -o yaml` (print YAML, create nothing) |
| `$now` | `--force --grace-period 0` (delete immediately; drills only) |

Commands worth knowing by heart:

```bash
k api-resources                                   # every resource type and its short name (po, svc, deploy, netpol...)
k explain deploy.spec.strategy                    # field documentation
k get events --sort-by=.lastTimestamp             # what just happened, newest last
k describe pod <name>                             # read Events at the bottom first
k logs <pod> -c <container> --previous            # logs from the crashed run
k auth can-i list pods --as=system:serviceaccount:<ns>:<sa>   # test RBAC
k config set-context --current --namespace=<ns>   # switch default namespace
```

**Habits that save points on the exam:**
- Read the task's namespace and switch to it first.
- Generate YAML instead of typing it.
- Check your work with `get` and `describe` before moving on.

## Lessons from your lab

Add to this list as you go.

- Topology spread rules count a down node as an empty node unless `nodeTaintsPolicy: Honor` is set, so pods can get stuck Pending.
- Pods on an unreachable node stay `Terminating` until the node returns. Force-delete only when you're sure it's gone.
- Kubernetes doesn't rebalance running pods. `k rollout restart deploy <name>` re-spreads them.
- On K3s, `kubectl` reads the root-only `/etc/rancher/k3s/k3s.yaml` unless `KUBECONFIG` is set.
- `ssh host 'sudo ...'` needs `ssh -t` so sudo can ask for the password.
- K3s's built-in `kubectl` prints `config.yaml: permission denied` warnings. The upstream `kubectl` in `~/.local/bin` doesn't.
- Quantities have no space: `128Mi`, not `128 Mi`. For memory, `m` means milli, so use `Mi`/`Gi`.
- Test NetworkPolicies from long-lived pods with `k exec`. A `run --rm` pod can fire before the policy controller knows it, and gets wrongly rejected.
- On K3s, traffic blocked by a NetworkPolicy can show `Connection refused`, not only a timeout.
- A pod pinned to a down node (by `nodeSelector`) stays `Pending`. Check `k get nodes` before blaming the YAML.
