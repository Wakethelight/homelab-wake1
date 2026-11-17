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
- **Shipped:** deployed the pi lab, fully up now. performed smoke screen. Took a little to complete, but as expected
- **Broke (and how I found it):** the initial ssh key for the pi imager wasnt working. I figured it was something with the key. when I did a check in the authorized kkeys on the pi-gw, I noticed there was no key there. So I was screwing up something on the initial pi imager for the ssh key.
- **Learned:** it is required to paste into the keys when doing the PI imager to correctly do the public key. 
  - Spread rules count down nodes unless nodeTaintsPolicy: Honor is set.
  - Pods on an unreachable node stay Terminating until it returns. You can force-delete with --force --grace-period 0, the $now alias on the node, but only when you’re sure the node is really gone.
  - Kubernetes doesn’t rebalance on its own.
- **Commands I looked up twice:** n/a atm. 
- **Next week:** Azure foundation (see docs/week-01.md)


## Week 1 (Nov 16 2026): Azure Foundation
- **Shipped:** drills 1-5 guided, state storage account $sa  = "stlabtfstate19140" 
- **Broke:** pi-node2 dropped offline at 19:40, SSD likely browned out
  - Found it with `k describe node pi-node2` → `Kubelet stopped posting node status`
  - pi-node2 was still down after initial restart. restarted again and its up
  - one thing to note is ive been having a lot of trouble navigating vi whe on the pi nodes. whenever I press an arrow key to move around when in insert mode, it adds characters. theres also been some other issues. So I have been trying to learn nano instead as the behavior seems slightly more consistent
- **Learned:** 
  - a pending pod's answer is in the Events at the bottom of `describe`
  - the hardest part is needing to get used to pulling the yamls from the source in the kubernetes docs. if I can get like, a reference of where to look or what to pull from, I think that might be helful in the future. 
  - I didnt do the jsonpath parts for the drill 5 step 4. it seems very tedious to do. I might just need to get more practice with it. 
  - I definitely need to work on syntax for commands for creating namespace vs using namespace. 
- **Commands I looked up twice:**
  ```bash
  k get endpointslices -l kubernetes.io/service-name=web
  ```
- Next week: