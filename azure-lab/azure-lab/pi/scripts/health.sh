#!/usr/bin/env bash
# Quick hardware / OS health report. Safe to run any time:   bash ~/pi/scripts/health.sh

echo "== host =="
hostname
tr -d '\0' < /proc/device-tree/model 2>/dev/null; echo

echo
echo "== root device (want /dev/sda* or /dev/nvme*; /dev/mmcblk0* means it booted from SD) =="
findmnt -n -o SOURCE,FSTYPE /

echo
echo "== USB storage link (want 5000M and Driver=uas; 480M means a USB 2 cable/port) =="
lsusb -t 2>/dev/null | grep -i 'mass storage' || echo "no USB mass storage found"

echo
echo "== power / thermal (want throttled=0x0) =="
vcgencmd get_throttled 2>/dev/null || echo "vcgencmd not available"
vcgencmd measure_temp 2>/dev/null || true

echo
echo "== memory =="
free -h | sed -n 1,2p

echo
echo "== memory cgroup enabled (want 1) =="
awk '$1=="memory"{print $4}' /proc/cgroups

echo
echo "== swap (want empty) =="
swapon --show

echo
echo "== k3s =="
systemctl is-active k3s 2>/dev/null || echo "not installed / not running"
