#!/usr/bin/env bash
# Pin a lab device to a fixed address via a DHCP reservation on pi-gw.
# Run ON pi-gw:   sudo bash ~/pi/scripts/gateway-reserve.sh <mac> <hostname> <ip>
# Example:        sudo bash ~/pi/scripts/gateway-reserve.sh d8:3a:dd:12:34:56 pi-node1 10.50.0.11
# Find MACs with: cat /var/lib/misc/dnsmasq.leases
# Afterwards reboot the node (or replug power) so it renews its lease.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
[[ $# -eq 3 ]] || { echo "usage: sudo bash $0 <mac> <hostname> <ip>" >&2; exit 1; }

mac="${1,,}"; host="$2"; ip="$3"
[[ "$mac" =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ ]] || { echo "Bad MAC: $mac" >&2; exit 1; }
[[ "$host" =~ ^[a-z0-9-]+$ ]]                  || { echo "Bad hostname: $host" >&2; exit 1; }
[[ "$ip" =~ ^10\.50\.0\.[0-9]{1,3}$ ]]         || { echo "IP must be in 10.50.0.0/24" >&2; exit 1; }

conf=/etc/dnsmasq.d/lab.conf
[[ -f "$conf" ]] || { echo "$conf not found. Run gateway-setup.sh first." >&2; exit 1; }

# Replace any existing reservation for this host
sed -i "/^dhcp-host=.*,${host},/d" "$conf"
echo "dhcp-host=${mac},${host},${ip}" >> "$conf"

dnsmasq --test
systemctl restart dnsmasq
echo "Reserved ${ip} for ${host} (${mac}). Reboot the node to pick it up."
