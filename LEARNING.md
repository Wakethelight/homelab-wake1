# Learning log

How this works:
- The plan for each week lives in `docs/week-NN.md`. Claude writes and replaces those.
- Your log for each week lives in `docs/learning/week-NN.md`. Only you write those. Claude gives you a pre-filled skeleton on Monday and 3-5 lines on Friday.
- This file holds only what spans weeks: the index, the benchmarks, the commands cheat sheet, and the "at work I would check first" list.
- To start a new week, copy `docs/learning/_template.md` to `docs/learning/week-NN.md`.

## Index

- [Week 0 (Nov 13-15 2026): Pi lab](docs/learning/week-00.md)
- [Week 1 (Nov 16 2026): Azure foundation](docs/learning/week-01.md)
- [Week 2 (Nov 23 2026): Azure Policy as Code](docs/learning/week-02.md)
- [Week 3 (Nov 30 2026): Private Link and private DNS](docs/learning/week-03.md)

## Benchmarks (Week 0)

Run `bash ~/pi/scripts/etcd-fsync-test.sh` on each node. Target: 99th percentile fdatasync under 10,000 usec (10 ms).

| Node | Drive | USB link (`lsusb -t`) | fsync p99 (usec) | Notes |
|---|---|---|---|---|
| pi-node1 | 1000MB/s SanDisk | | 627 | Later failed (see Week 3 log) |
| pi-node2 | 600MB/s SanDisk | | 498 | |
| pi-node3 | 600MB/s SanDisk | | 627 | |

## Commands I keep looking up

- `k get endpointslices -l kubernetes.io/service-name=web`: the pod IPs behind a Service.
- `k describe node <node>`: read Conditions and Events when a node drops (for example "Kubelet stopped posting node status").
- `kubectl apply -k .`: apply a Kustomize directory. Use `-k`, not `-f`, wherever a `kustomization.yaml` exists.
- `kubectl create job --from=cronjob/<name> <job-name>`: run a CronJob now to test it.
- `kubectl auth can-i <verb> <resource> --as=system:serviceaccount:<ns>:<name>`: test RBAC as a ServiceAccount.
- `kubectl get ingressclass -o wide`: which controller owns each Ingress class.
- `curl -H "Host: <name>" http://<ip>/`: test an Ingress before touching DNS.
- `helm list -A`: every Helm release in every namespace.
- `ssh -t <host> 'sudo ...'`: the `-t` is needed when sudo asks for a terminal.
- `gh pr create --fill`: open a PR from the current branch, taking the title and body from your commit message.
- `gh pr checks --watch`: follow the PR's CI checks until they finish.

## At work I would check first

- At work, I want to create a dashboard or something in Azure that would be helpful to give something like a snapshot of the environment. Though I don't know what that really looks like. Maybe I need help creating a list of things I should check first in an Azure environment each day to get more familiar.