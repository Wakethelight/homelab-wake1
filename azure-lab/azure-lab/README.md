# azure-lab

A personal learning lab, built from code: **Azure** (networking, policy, AKS, AI) on one side and a **4-Pi home cluster** (K3s) on the other, tied together with Terraform, GitHub Actions, Helm and a small "Lab Console" app.

Learning and reference only. Nothing here is connected to, or copied into, any work system.

## Where to start

| I want to... | Open |
|---|---|
| Build the Pi lab (Week 0) | [docs/pi-lab.md](docs/pi-lab.md) |
| See the 14-week plan | [ROADMAP.md](ROADMAP.md) |
| Do this week's work | [docs/week-01.md](docs/week-01.md) |
| Log what I learned | [LEARNING.md](LEARNING.md) |
| See why the network looks the way it does | [docs/adr/0001-pi-lab-network.md](docs/adr/0001-pi-lab-network.md) |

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
| 10.61.0.0/16, 10.62.0.0/16 | Azure spoke VNets |
| 10.244.0.0/16 | AKS Azure CNI Overlay pod CIDR (default) |

## Repo layout

```
azure-lab/
├─ docs/                 runbooks, weekly checklists, ADRs
├─ pi/                   configs + scripts that run ON the Pis (gateway/, scripts/)
├─ scripts/              PowerShell helpers that run on your Windows PC
├─ k8s/                  manifests (smoke tests now; Lab Console chart later)
├─ terraform/envs/
│  ├─ guardrails/        persistent: budget alerts (never destroyed)
│  └─ lab/               ephemeral: networks, VMs, AKS... (destroyed after each session)
└─ .github/              weekly-issue reminder + Terraform CI (example, enabled in Week 1)
```

## Ground rules

- **No secrets in git.** Tokens, kubeconfigs, `*.tfvars`, `backend.hcl` are in `.gitignore`. Use SOPS + age for anything that must be committed.
- **Cost:** a budget alert is the first Azure resource you create. Destroy `terraform/envs/lab` at the end of every session.
- **Pin versions** (providers, charts, K3s) once something works.
- **Commit weekly** and write a short entry in `LEARNING.md`. That log is the proof you're growing.
