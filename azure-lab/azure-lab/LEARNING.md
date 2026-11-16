# Learning log

One entry per week, written in the Friday review (15 min). Short beats thorough.

## Benchmarks (Week 0)

Run `bash ~/pi/scripts/etcd-fsync-test.sh` on each node. Target: 99th percentile fdatasync under 10,000 usec (10 ms).

| Node | Drive | USB link (`lsusb -t`) | fsync p99 (usec) | Notes |
|---|---|---|---|---|
| pi-node1 | 1000MB/s SanDisk | | | |
| pi-node2 | 600MB/s SanDisk | | | |
| pi-node3 | 600MB/s SanDisk | | | |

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
- Shipped:
- Broke (and how I found it):
- Learned:
- Commands I looked up twice:
- Next week: Azure foundation (see docs/week-01.md)
