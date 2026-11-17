# ADR 0001: Pi lab network design

- **Status:** accepted
- **Date:** 2026-11-13

## Context

Four Pis (one Pi 4, three Pi 5) and an unmanaged 8-port gigabit switch. The old setup had every Pi on both Wi-Fi and a private network. Goals: reach any node from my PCs, keep cluster traffic off Wi-Fi, and practice the same hub-and-spoke ideas used in Azure.

## Decision

- The Pi 4 (`pi-gw`) is the **only** device on Wi-Fi. It acts as the lab's gateway: NAT, default-deny firewall (nftables), DHCP + DNS (dnsmasq), and a Tailscale subnet router.
- The three Pi 5s sit on the isolated lab LAN `10.50.0.0/24`, wired to the switch only. The switch is **not** connected to the home router.
- Node addresses come from DHCP reservations on the gateway (`10.50.0.11-13`), and K3s is pinned to them with `node-ip`.
- Remote access is through Tailscale (subnet route `10.50.0.0/24`). A static route on the home router is an optional extra.
- K3s: 3 servers with embedded etcd (HA), secrets encryption at rest on, nodes boot and run from SSD.

## Consequences

- One door into the lab, easy to reason about and to firewall.
- The gateway is a single point of failure for the lab LAN (DHCP, DNS, NAT, remote access). Acceptable for a lab; it's also a good outage to practice around.
- No overlap with Azure ranges (`10.60-62.0.0/16`), so VPN/Arc experiments later don't need renumbering.
- Switching to VLANs later (managed switch) won't change the design.
