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
- Shipped:
- Broke (and how I found it):
- Learned:
- Commands I looked up twice:
- Next week:
```

## Week 0 (Nov 13-15 2026): Pi lab
- Shipped: deployed the pi lab, fully up now. performed smoke screen. Took a little to complete, but as expected
- Broke (and how I found it):
- Learned: to be honest, not much learned here, was mostly imaging the pi's. I did learn what is required to paste into the keys when doing the imager to correctly do the public key. 
- Spread rules count down nodes unless nodeTaintsPolicy: Honor is set.
- Pods on an unreachable node stay Terminating until it returns. You can force-delete with --force --grace-period 0, the $now alias on the node, but only when you’re sure the node is really gone.
- Kubernetes doesn’t rebalance on its own.

- Commands I looked up twice: n/a atm. 
- Next week: Azure foundation (see docs/week-01.md)
