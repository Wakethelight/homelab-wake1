#!/usr/bin/env bash
# Runs ON the spoke VM (via az vm run-command). Answers three questions in order:
#   1. What does this name resolve to?   2. Can I open TCP 443?   3. What does the service say?
# Usage: dns-check.sh <storage-account-name>
# No package installs happen here: the VM has no internet route (see the UDR in lab-core).

acct="${1:?usage: dns-check.sh <storage-account-name>}"
fqdn="${acct}.blob.core.windows.net"

echo "== 1. resolver in use"
resolvectl status 2>/dev/null | grep -E 'Current DNS Server|DNS Servers' | head -2

echo
echo "== 2. name resolution for ${fqdn}"
if command -v nslookup >/dev/null 2>&1; then
  nslookup "${fqdn}"
else
  echo "(nslookup is not installed on this image; using python3 to show the canonical name and addresses)"
  python3 - "${fqdn}" <<'PY'
import socket, sys
name = sys.argv[1]
print("name      :", name)
try:
    canon, aliases, addrs = socket.gethostbyname_ex(name)
    print("canonical :", canon)
    print("addresses :", ", ".join(addrs))
except socket.gaierror as err:
    print("RESULT    : cannot resolve (", err, ")  <- NXDOMAIN or no answer")
PY
fi
echo "-- getent (what applications see):"
getent ahostsv4 "${fqdn}" | awk '{print $1}' | sort -u

echo
echo "== 3. TCP 443 (5 second limit)"
if timeout 5 bash -c "exec 3<>/dev/tcp/${fqdn}/443" 2>/dev/null; then
  echo "TCP 443: open"
else
  echo "TCP 443: FAILED or timed out"
fi

echo
echo "== 4. HTTPS (8 second limit; no credentials sent, so a 403 from the service is GOOD news)"
curl -sS -m 8 -o /tmp/dns-check-body.txt -w 'http_code=%{http_code} remote_ip=%{remote_ip}\n' "https://${fqdn}/?comp=list" || echo "curl failed (see message above)"
head -c 300 /tmp/dns-check-body.txt 2>/dev/null; echo
