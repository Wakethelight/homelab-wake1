#!/usr/bin/env bash
# Install a K3s server (embedded etcd, HA).
#   First server:   sudo K3S_TOKEN=... bash k3s-server.sh init <this-node-ip>
#   Join a server:  sudo K3S_TOKEN=... bash k3s-server.sh join <this-node-ip> <first-server-ip>
# Optional: K3S_VERSION=v1.xx.x+k3s1 pins a version (otherwise the "stable" channel is used).
# To rebuild a node: sudo /usr/local/bin/k3s-uninstall.sh   (then run this again)
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }

MODE="${1:-}"; NODE_IP="${2:-}"; FIRST="${3:-}"
: "${K3S_TOKEN:?Set K3S_TOKEN, e.g. sudo K3S_TOKEN=... bash k3s-server.sh init 10.50.0.11}"

case "$MODE" in
  init) ;;
  join) [[ -n "$FIRST" ]] || { echo "join needs the first server's IP" >&2; exit 1; } ;;
  *)    echo "usage: sudo K3S_TOKEN=... bash k3s-server.sh init <ip> | join <ip> <first-ip>" >&2; exit 1 ;;
esac
[[ "$NODE_IP" =~ ^10\.50\.0\.[0-9]{1,3}$ ]] || { echo "Node IP should be in 10.50.0.0/24" >&2; exit 1; }

CONF=/etc/rancher/k3s/config.yaml
if [[ -e "$CONF" && "${FORCE:-0}" != "1" ]]; then
  echo "$CONF already exists. Uninstall first (/usr/local/bin/k3s-uninstall.sh) or run with FORCE=1." >&2
  exit 1
fi

install -d -m 0755 /etc/rancher/k3s
umask 077
{
  echo "token: \"${K3S_TOKEN}\""
  echo "node-ip: ${NODE_IP}"
  echo "secrets-encryption: true"
  echo "write-kubeconfig-mode: \"0600\""
  echo "etcd-snapshot-schedule-cron: \"0 */6 * * *\""
  echo "etcd-snapshot-retention: 10"
  echo "tls-san:"
  for ip in 10.50.0.11 10.50.0.12 10.50.0.13; do echo "  - ${ip}"; done
  if [[ "$MODE" == "init" ]]; then
    echo "cluster-init: true"
  else
    echo "server: https://${FIRST}:6443"
  fi
} > "$CONF"
chmod 600 "$CONF"
umask 022

echo "==> Installing K3s ($MODE)"
if [[ -n "${K3S_VERSION:-}" ]]; then export INSTALL_K3S_VERSION="$K3S_VERSION"; fi
curl -sfL https://get.k3s.io | sh -s - server

echo "==> Waiting for this node to be Ready (up to 3 min)"
for _ in $(seq 1 60); do
  if k3s kubectl get node "$(hostname)" 2>/dev/null | grep -qw Ready; then break; fi
  sleep 3
done
k3s kubectl get nodes -o wide || true
k3s --version
