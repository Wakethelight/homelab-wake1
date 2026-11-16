#!/usr/bin/env bash
# Prepare a Pi 5 for K3s: updates, bootloader, memory cgroup, swap off, SSH hardening, auto security updates.
# Run ON each node:   sudo bash ~/pi/scripts/node-prep.sh
# Safe to re-run.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
REBOOT=0

echo "==> OS updates + tools"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
DEBIAN_FRONTEND=noninteractive apt-get install -y curl jq fio usbutils unattended-upgrades

echo "==> Bootloader (EEPROM)"
if command -v rpi-eeprom-update >/dev/null; then
  rpi-eeprom-update -a || true
  echo "   (if an update was staged it applies on the next reboot)"
fi

echo "==> Memory cgroup (kubelet needs it)"
if [[ "$(awk '$1=="memory"{print $4}' /proc/cgroups)" != "1" ]]; then
  CMDLINE=/boot/firmware/cmdline.txt
  if ! grep -q 'cgroup_enable=memory' "$CMDLINE"; then
    cp "$CMDLINE" "${CMDLINE}.bak"
    sed -i '1 s/$/ cgroup_memory=1 cgroup_enable=memory/' "$CMDLINE"
    echo "   added cgroup flags to $CMDLINE (backup: ${CMDLINE}.bak)"
  fi
  REBOOT=1
else
  echo "   already enabled"
fi

echo "==> Swap off (Kubernetes prefers it; also spares the SSD)"
if systemctl list-unit-files 2>/dev/null | grep -q '^dphys-swapfile'; then
  dphys-swapfile swapoff || true
  systemctl disable --now dphys-swapfile || true
else
  echo "   no dphys-swapfile unit found; check 'swapon --show' manually"
fi

echo "==> SSH hardening (only if a key is already installed for $SUDO_USER)"
if [[ -n "${SUDO_USER:-}" && -s "/home/${SUDO_USER}/.ssh/authorized_keys" ]]; then
  cat > /etc/ssh/sshd_config.d/10-lab-hardening.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
  sshd -t && systemctl reload ssh
  echo "   password logins disabled"
else
  echo "   skipped: no authorized_keys for the invoking user"
fi

echo "==> Automatic security updates (no automatic reboots)"
dpkg-reconfigure -f noninteractive unattended-upgrades

echo
if [[ "$REBOOT" == "1" ]]; then
  echo "REBOOT REQUIRED (cgroup change). Run: sudo reboot"
else
  echo "Reboot recommended once so any staged bootloader update applies: sudo reboot"
fi
echo "Afterwards: bash ~/pi/scripts/health.sh"
