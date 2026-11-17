#!/usr/bin/env bash
# Configure pi-gw as the lab gateway:
#   static lab NIC, IP forwarding, nftables firewall + NAT, dnsmasq DHCP/DNS.
# Run ON pi-gw:   sudo bash ~/pi/scripts/gateway-setup.sh
# Safe to re-run.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
command -v nmcli >/dev/null || { echo "NetworkManager (nmcli) not found. This runbook assumes Raspberry Pi OS Bookworm or newer." >&2; exit 1; }

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GW_DIR="$(cd "$HERE/../gateway" && pwd)"
LAB_IF="eth0"
LAB_ADDR="10.50.0.1/24"

echo "==> Packages"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y nftables dnsmasq curl jq usbutils

echo "==> Lab interface ($LAB_IF = $LAB_ADDR, never the default route)"
if nmcli -t -f NAME con show | grep -qx lab; then
  nmcli con modify lab ipv4.method manual ipv4.addresses "$LAB_ADDR" \
    ipv4.never-default yes ipv6.method disabled
else
  nmcli con add type ethernet ifname "$LAB_IF" con-name lab \
    ipv4.method manual ipv4.addresses "$LAB_ADDR" ipv4.never-default yes \
    ipv6.method disabled connection.autoconnect yes connection.autoconnect-priority 100
fi
# Stop any other wired profile (the default DHCP one) from competing for eth0.
while IFS=: read -r name type; do
  if [[ "$type" == "802-3-ethernet" && "$name" != "lab" ]]; then
    nmcli con modify "$name" connection.autoconnect no || true
  fi
done < <(nmcli -t -f NAME,TYPE con show)
nmcli con up lab || echo "   (eth0 has no link yet; it comes up when the switch is cabled)"

echo "==> IP forwarding"
install -m 0644 "$GW_DIR/sysctl-forward.conf" /etc/sysctl.d/99-lab-forward.conf
sysctl --system >/dev/null

echo "==> Firewall + NAT (nftables)"
nft -c -f "$GW_DIR/nftables.conf"            # syntax check only; aborts here on error
install -m 0644 "$GW_DIR/nftables.conf" /etc/nftables.conf
systemctl enable nftables                    # loads the file at boot
nft -f /etc/nftables.conf                    # apply now (do NOT restart the service: its stop action flushes every rule, including Tailscale's)

echo "==> DHCP + DNS (dnsmasq)"
# Keep any reservations already added by gateway-reserve.sh.
if [[ -f /etc/dnsmasq.d/lab.conf ]] && grep -q '^dhcp-host=' /etc/dnsmasq.d/lab.conf; then
  grep '^dhcp-host=' /etc/dnsmasq.d/lab.conf > /tmp/lab-reservations.$$
  install -m 0644 "$GW_DIR/lab.conf" /etc/dnsmasq.d/lab.conf
  cat /tmp/lab-reservations.$$ >> /etc/dnsmasq.d/lab.conf
  rm -f /tmp/lab-reservations.$$
else
  install -m 0644 "$GW_DIR/lab.conf" /etc/dnsmasq.d/lab.conf
fi
dnsmasq --test
systemctl enable dnsmasq
systemctl restart dnsmasq

echo
echo "==> Done. Current state:"
ip -br addr show "$LAB_IF" wlan0 2>/dev/null || true
systemctl is-active dnsmasq nftables || true
cat <<'EOF'

Next:
  1. Install Tailscale and advertise the lab subnet:
       curl -fsSL https://tailscale.com/install.sh | sh
       sudo tailscale up --advertise-routes=10.50.0.0/24 --hostname=pi-gw
  2. Approve the subnet route (and disable key expiry) in the Tailscale admin console.
  3. Keep this SSH session open until a second one works.
EOF
