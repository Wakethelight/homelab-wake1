# homelab-wake1

A personal learning lab, built from code: **Azure** (networking, policy, AKS, AI) on one side and a **4-Pi home cluster** (K3s) on the other, tied together with Terraform, GitHub Actions, Helm and a small "Lab Console" app.

Learning and reference only. Nothing here is connected to, or copied into, any work system.

## Where to start

| I want to... | Open |
|---|---|
| Build the Pi lab (Week 0) | [docs/pi-lab.md](docs/pi-lab.md) |
| See the 14-week plan | [ROADMAP.md](ROADMAP.md) |
| Do this week's work | [docs/week-05.md](docs/week-05.md) (Weeks 1 - 4: [week-01](docs/week-01.md), [week-02](docs/week-02.md), [week-03](docs/week-03.md), [week-04](docs/week-04.md)) |
| Log what I learned | [docs/learning/learning-week-05.md](docs/learning/learning-week-05.md) |
| See why the network looks the way it does | [docs/adr/0001-pi-lab-network.md](docs/adr/0001-pi-lab-network.md) |
| See what is permanent vs ephemeral in Azure, and why | [docs/adr/0002-resource-lifecycle.md](docs/adr/0002-resource-lifecycle.md) |
| Troubleshoot "I can't reach X" in Azure | [docs/runbooks/cant-reach-x.md](docs/runbooks/cant-reach-x.md) |

## Hardware

| Host | Hardware | Boots from | Role | Lab IP |
|---|---|---|---|---|
| `pi-gw` | Pi 4 | microSD | Gateway: NAT, firewall, DHCP/DNS, Tailscale subnet router | 10.50.0.1 |
| `pi-node1` | Pi 5 8GB | USB SSD (1000MB/s) | K3s server (embedded etcd) | 10.50.0.11 |
| `pi-node2` | Pi 5 8GB | USB SSD (600MB/s) | K3s server | 10.50.0.12 |
| `pi-node3` | Pi 5 8GB | USB SSD (600MB/s) | K3s server | 10.50.0.13 |

Switch: TL-SG108 (unmanaged, gigabit). Only `pi-gw` touches Wi-Fi.

## Address plan

Nothing overlaps, so the home lab and Azure can be joined later (VPN, Arc, peering practice).

| Range | Use |
|---|---|
| 192.168.x.0/24 | Home Wi-Fi (whatever your router uses) |
| 10.50.0.0/24 | Pi lab LAN |
| 10.42.0.0/16, 10.43.0.0/16 | K3s pods / services (defaults) |
| 10.60.0.0/16 | Azure hub VNet |
| 10.61.0.0/16, 10.62.0.0/16 | Azure spoke VNets (spoke 1 in use: `10.61.1.0/24` workloads, `10.61.2.0/24` private endpoints) |
| 10.244.0.0/16 | AKS Azure CNI Overlay pod CIDR (default) |

## Repo layout

```
homelab-wake1/
├─ docs/                 weekly guides, ADRs, runbooks
├─ pi/                   configs + scripts that run ON the Pis (gateway/, scripts/)
├─ scripts/              PowerShell helpers for your Windows PC (vm/ holds scripts run on the Azure VM)
├─ k8s/                  manifests (smoke tests now; Lab Console chart later)
├─ terraform/
│  ├─ modules/           tags, resource-group, linux-vm
│  ├─ policies/          custom policy definitions as JSON
│  └─ envs/
│     ├─ guardrails/     permanent: budget and Azure Policy (applied on merge)
│     ├─ lab-core/       permanent: hub/spoke network, private DNS (applied on merge)
│     └─ lab-ephemeral/  ephemeral: VM, private endpoints, later AKS (manual apply, destroyed nightly)
└─ .github/              weekly-issue reminder, Terraform CI, manual lab dispatch, nightly cleanup, policy report
```

## Ground rules

- **No secrets in git.** Tokens, kubeconfigs, `*.tfvars`, `backend.hcl` are in `.gitignore`. Use SOPS + age for anything that must be committed.
- **Cost:** a budget alert is the first Azure resource you create. Anything with an hourly meter goes in `terraform/envs/lab-ephemeral`, which a nightly workflow destroys (ADR 0002). Pause that with the `LAB_KEEP_UNTIL` repo variable (UTC date) only when you mean to.
- **Pin versions** (providers, charts, K3s) once something works.
- **Commit weekly** and write a short entry in `LEARNING.md`. That log is the proof you're growing.
