#!/usr/bin/env bash
# etcd-style disk test (the benchmark from the etcd docs): many tiny writes, each followed by fdatasync.
# Read the "sync percentiles" block: the 99.00th percentile should be under 10,000 usec (10 ms).
# Run ON a node:   bash ~/pi/scripts/etcd-fsync-test.sh
set -euo pipefail

command -v fio >/dev/null || { echo "Install fio first: sudo apt install -y fio" >&2; exit 1; }

DIR="${1:-$HOME/fiotest}"
OUT="$(mktemp)"
mkdir -p "$DIR"

fio --rw=write --ioengine=sync --fdatasync=1 --directory="$DIR" \
    --size=22m --bs=2300 --name=etcd-fsync > "$OUT"

echo
echo "== fsync latency (this is the number that matters) =="
grep -A 14 'fsync/fdatasync' "$OUT" || cat "$OUT"

rm -rf "$DIR" "$OUT"
