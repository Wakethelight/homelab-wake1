# Week 0 (Nov 13-15 2026): Pi lab

- **Shipped:** Deployed the Pi lab, fully up. Ran the smoke test. Took a little while, but as expected.
- **Broke (and how I found it):** The SSH key from Pi Imager wasn't working. I checked `authorized_keys` on pi-gw and there was no key there, so I had messed up the key step in Pi Imager.
- **Learned:**
  - Paste the whole public key line into the Pi Imager SSH box.
  - Spread rules count down nodes unless `nodeTaintsPolicy: Honor` is set.
  - Pods on an unreachable node stay `Terminating` until it returns. You can force-delete with `--force --grace-period 0` (the `$now` alias on the node), but only when you're sure the node is really gone.
  - Kubernetes doesn't rebalance on its own.
- **Commands I looked up twice:** n/a at the moment.
- **Next week:** Azure foundation (see `docs/week-01.md`).
