# Week 0: build the Pi lab

**Result:** one gateway Pi plus a 3-node HA K3s cluster on an isolated lab network, booted from SSDs and reachable from your Windows PC through Tailscale.

```
Home Wi-Fi ──wlan0── [pi-gw  Pi 4] ──eth0── [TL-SG108 switch] ──┬── pi-node1  10.50.0.11 ┐
                      10.50.0.1                                  ├── pi-node2  10.50.0.12 ├ K3s servers
                      NAT · firewall · DHCP/DNS · Tailscale      └── pi-node3  10.50.0.13 ┘ (embedded etcd)
```

Design reasons are in [ADR 0001](adr/0001-pi-lab-network.md). `<user>` below means the username you set in Imager.

| When | What | Time |
|---|---|---|
| Friday night | Prep: tools, keys, flash everything. **No new cables needed.** | 60-90 min |
| Saturday | Wire it, gateway, bring up the nodes | 1.5-2 hr |
| Sunday | Node prep, disk tests, K3s, kubectl, HA drill | 2 hr |

---

## Friday night: prep

### 1. Install tools (PowerShell, normal user)

```powershell
winget install --id Git.Git -e
winget install --id GitHub.cli -e
winget install --id Tailscale.Tailscale -e
winget install --id Kubernetes.kubectl -e
winget install --id Helm.Helm -e
winget install --id Hashicorp.Terraform -e
winget install --id Microsoft.AzureCLI -e
winget install --id RaspberryPi.RaspberryPiImager -e
```

Close and reopen PowerShell. If an ID fails, `winget search <name>` finds the current one.

### 2. SSH key

```powershell
ssh-keygen -t ed25519 -C "azure-lab" -f $HOME\.ssh\id_ed25519_lab
Get-Content $HOME\.ssh\id_ed25519_lab.pub
```

Use a passphrase. Copy the `.pub` line; you'll paste it into Imager. Then add the host aliases from [ssh-config.example](ssh-config.example) to `$HOME\.ssh\config` (replace `<user>`).

### 3. Tailscale

Open Tailscale from the system tray and sign in. That creates your tailnet; the gateway joins it tomorrow.

### 4. Label hardware

- Drive labels: **node1 = the 1000MB/s drive**, node2 and node3 = the 600MB/s drives.
- Sticker each Pi: `pi-gw` (the Pi 4), `pi-node1..3` (the Pi 5s).

### 5. Flash with Raspberry Pi Imager

For each device: pick **Raspberry Pi OS Lite (64-bit)**, pick the target drive **by size** (Imager erases it), and fill in the customisation settings:

| Pi | Write to | Hostname | Wi-Fi |
|---|---|---|---|
| Pi 4 | microSD (128GB) | `pi-gw` | **yes**, your home network |
| Pi 5 #1 | 1000MB/s SSD | `pi-node1` | no |
| Pi 5 #2 | 600MB/s SSD | `pi-node2` | no |
| Pi 5 #3 | 600MB/s SSD | `pi-node3` | no |

Same on all four: same username, locale/time zone America/New_York, keyboard `us`, **SSH enabled with public-key authentication only**, your public key pasted in.

Plug each SSD into the PC with its own USB-C cable (not the ones you're replacing). Eject each drive safely when Imager finishes.

### 6. Create the GitHub repo

```powershell
cd <where-you-unzipped>\azure-lab
git init -b main
git add .
git commit -m "scaffold: azure-lab"
gh auth login
gh repo create azure-lab --private --source . --push
.\scripts\New-LabIssues.ps1
```

The last line creates a milestone per phase and an issue per week (run it once). The weekly reminder workflow starts running from next Monday.

**Stop here for tonight.**

---

## Saturday: hardware and the gateway

### 7. Wire it

1. **Pi 4:** microSD in, Ethernet to the switch.
2. **Pi 5 x3:** **no SD card.** Ethernet to the switch, SSD into a **blue** USB 3 port using the new cable.
3. Power the switch. **Do not connect the switch to your home router.** The lab LAN stays isolated.
4. Power `pi-gw` first and give it two minutes.

### 8. Reach `pi-gw`

Find its Wi-Fi address in your router's client list, or try `ping pi-gw.local`. Then:

```powershell
ssh <user>@pi-gw.local
```

(Use the IP if `.local` doesn't resolve.) Accept the host key. Exit and copy the repo's Pi files over:

```powershell
cd <repo>\azure-lab
scp -r .\pi <user>@pi-gw.local:~/
```

### 9. Configure the gateway

```bash
ssh <user>@pi-gw.local
sudo bash ~/pi/scripts/gateway-setup.sh
```

The script gives `eth0` the static address `10.50.0.1/24`, turns on forwarding, loads the firewall and NAT (syntax-checked first), and starts DHCP/DNS. Then Tailscale:

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up --advertise-routes=10.50.0.0/24 --hostname=pi-gw
```

Open the login URL it prints. Then in the Tailscale admin console (Machines): `pi-gw` → ⋯ → **Edit route settings** → enable `10.50.0.0/24`, and **Disable key expiry**.

**Keep this SSH session open** and open a second one to test before you log out. If you lock yourself out, plug in a monitor and keyboard and run `sudo nft delete table inet labfw`.

Verify from your PC:

```powershell
tailscale status
Test-NetConnection 10.50.0.1 -Port 22
```

### 10. Bring up the nodes

Power the three Pi 5s. After 1-2 minutes, on `pi-gw`:

```bash
cat /var/lib/misc/dnsmasq.leases
```

Each line is `expiry  MAC  IP  hostname  client-id`. You should see `pi-node1`, `pi-node2`, `pi-node3` with addresses in `10.50.0.100-150`. Pin each one to its permanent address:

```bash
sudo bash ~/pi/scripts/gateway-reserve.sh 2c:cf:67:4c:a2:97 pi-node1 10.50.0.11
sudo bash ~/pi/scripts/gateway-reserve.sh 2c:cf:67:4c:ac:ed pi-node2 10.50.0.12
sudo bash ~/pi/scripts/gateway-reserve.sh 2c:cf:67:d4:e1:20 pi-node3 10.50.0.13
```

Reboot each node so it picks up its new address (from your PC, using the lease IP you saw):

```powershell
ssh <user>@<leased-ip> 'sudo reboot'
```

When they're back:

```powershell
.\scripts\Test-Lab.ps1
```

Expected: SSH is `True` for all four hosts. Port 6443 is `False` until K3s is installed.

**Cables:** swap in the new cables now, one node at a time, and confirm link speed in step 13.

---

## Sunday: the cluster

### 11. Copy the scripts and prep each node

```powershell
$u = 'wake'
foreach ($n in 'pi-node1','pi-node2','pi-node3') {
  scp -r .\pi "$u@${n}:~/"
  ssh -t $n 'sudo bash ~/pi/scripts/node-prep.sh'
  ssh -t $n 'sudo reboot'
}
```

`node-prep.sh` does OS updates, bootloader update, memory cgroup, swap off, SSH hardening and automatic security updates. Give the nodes 2 minutes to come back.

### 12. Check hardware health

```powershell
foreach ($n in 'pi-node1','pi-node2','pi-node3') { "=== $n ==="; ssh $n 'bash ~/pi/scripts/health.sh' }
```

| Check | Good | Bad means |
|---|---|---|
| Root device | `/dev/sda2` | `/dev/mmcblk0p2` = it booted from SD |
| USB link | `5000M`, `Driver=uas` | `480M` = USB 2 cable or port; swap the cable |
| `throttled` | `0x0` | anything else = power problem (see troubleshooting) |
| memory cgroup | `1` | `0` = reboot; check `cmdline.txt` |
| swap | empty | |

### 13. Disk test (what etcd cares about)

```powershell
foreach ($n in 'pi-node1','pi-node2','pi-node3') { "=== $n ==="; ssh $n 'bash ~/pi/scripts/etcd-fsync-test.sh' }
```

Look at the `99.00th` percentile in the sync percentiles block. **Under 10,000 usec (10 ms) passes**; most SSDs land far below that. Record the three results in `LEARNING.md`.

### 14. Install K3s (HA, embedded etcd)

On `pi-node1`:

```bash
ssh pi-node1
export K3S_TOKEN=$(openssl rand -hex 32)
echo "$K3S_TOKEN"        # save this in your password manager now
sudo K3S_TOKEN="$K3S_TOKEN" bash ~/pi/scripts/k3s-server.sh init 10.50.0.11
```

Then join the others **one at a time** (wait for each to finish):

```bash
ssh pi-node2
sudo K3S_TOKEN="<token>" bash ~/pi/scripts/k3s-server.sh join 10.50.0.12 10.50.0.11

ssh pi-node3
sudo K3S_TOKEN="<token>" bash ~/pi/scripts/k3s-server.sh join 10.50.0.13 10.50.0.11
```

Check from `pi-node1`:

```bash
sudo k3s kubectl get nodes
```

Three nodes `Ready`, roles including `control-plane` and `etcd`.

### 15. Exam-style shell on `pi-node1`

The CKA is a Linux terminal, so practice in bash on the node, not PowerShell. On `pi-node1`:

```bash
mkdir -p ~/.kube
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown "$USER": ~/.kube/config && chmod 600 ~/.kube/config
cat >> ~/.bashrc <<'EOF'
alias k=kubectl
export do="--dry-run=client -o yaml"
export now="--force --grace-period 0"
source <(kubectl completion bash)
complete -o default -F __start_kubectl k
EOF
source ~/.bashrc
k get nodes
```


### 16. kubectl from your PC

```powershell
.\scripts\Get-PiKubeconfig.ps1 -User wake
$env:KUBECONFIG = "$HOME\.kube\pi-lab.yaml"
kubectl get nodes -o wide
```



### 17. Smoke test and HA drill

```powershell
kubectl apply -f k8s/smoke/hello.yaml
kubectl -n smoke get pods -o wide        # one pod per node
```

**Lose a node:**

```powershell
ssh -t pi-node3 'sudo poweroff'
kubectl get nodes                         # node3 goes NotReady; the API still answers (2 of 3 etcd members)
```

Wait about 5 minutes and watch `kubectl -n smoke get pods -o wide`: pods from node3 get rescheduled. Press node3's power button (or replug it) and watch it return.

**Take an etcd snapshot:**

```powershell
ssh -t pi-node1 'sudo k3s etcd-snapshot save --name week0; sudo k3s etcd-snapshot ls'
kubectl delete ns smoke
```

### 18. Commit and log

```powershell
git add -A
git commit -m "week 0: pi lab built"
git push
```

Fill in the benchmark table and the Week 0 entry in `LEARNING.md`.

---

## Done when

- [ ] All four Pis reachable from your PC over Tailscale
- [ ] The three nodes booted from SSD (`/dev/sda2`) with link speed `5000M`
- [ ] fsync p99 under 10 ms on all three drives
- [ ] `kubectl get nodes` shows 3 Ready servers from the PC and from `pi-node1`
- [ ] Smoke test spread 3 pods across 3 nodes
- [ ] Survived losing one node; took an etcd snapshot
- [ ] Everything committed and pushed

## Troubleshooting

| Symptom | Check |
|---|---|
| A node never shows up in the leases | Switch link lights; `journalctl -u dnsmasq -f` on the gateway; is the SD card still in a Pi 5? |
| A Pi 5 won't boot from the SSD | Remove any SD card; try the other blue port; if still stuck, boot once from an SD card, run `sudo raspi-config` → Advanced Options → Boot Order → USB Boot |
| SSD link is `480M` | Charge-only or USB 2 cable. Use a cable rated 5Gbps |
| `throttled` is not `0x0`, or SSD drops out | Under-voltage or low USB current. Use the 5A supply; if needed add `usb_max_current_enable=1` to `/boot/firmware/config.txt` and reboot |
| Can't reach `10.50.0.x` from the PC | Is the subnet route approved in Tailscale? `tailscale status` on the PC; is Tailscale connected? |
| Nodes can't reach the internet | On `pi-gw`: `sudo nft list ruleset`, `cat /proc/sys/net/ipv4/ip_forward`, and `ip route` (default route must be on `wlan0`) |
| `k3s` join fails | Same token on every node? `journalctl -u k3s -f`; clocks in sync (`timedatectl`)? Joined one at a time? |
| kube-proxy / iptables errors in the K3s log | `sudo apt install -y iptables`, then `sudo systemctl restart k3s` |
| Reflashed a Pi and SSH complains about host keys | `ssh-keygen -R <host-or-ip>` |

## Rebuilding later

- Reset a K3s node: `sudo /usr/local/bin/k3s-uninstall.sh`, then run `k3s-server.sh` again. If you remove the first node, join the others to a surviving server.
- Re-image any Pi from Imager. The scripts are idempotent.
- Spare SD cards: keep one flashed with the same OS as recovery media.
