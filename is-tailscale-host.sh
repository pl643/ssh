#!/bin/sh
# is-tailscale-host.sh <target>
# Exit 0 if <target> is a member of the local Tailscale tailnet
# (matches Self or any Peer by HostName, DNSName, TailscaleIPs, AllowedIPs).
# Exits 1 otherwise, and on any error (fail closed -> normal host-key prompt).
set -u

[ "$#" -ge 1 ] || exit 1
[ -n "$1" ] || exit 1

python3 - "$1" <<'PY'
import json, ipaddress, subprocess, sys

target = sys.argv[1].strip().rstrip('.').lower()
if not target:
    sys.exit(1)

try:
    out = subprocess.check_output(
        ["tailscale", "status", "--json"],
        text=True, stderr=subprocess.STDOUT)
    data = json.loads(out)
except Exception:
    sys.exit(1)

nodes = []
self = data.get("Self")
if isinstance(self, dict):
    nodes.append(self)
peers = data.get("Peer")
if isinstance(peers, dict):
    for _, node in peers.items():
        if isinstance(node, dict):
            nodes.append(node)

# Target may be an IP address: compare against TailscaleIPs and AllowedIPs.
try:
    ip = ipaddress.ip_address(target)
except ValueError:
    ip = None

matched = False

if ip is not None:
    for node in nodes:
        for addr in node.get("TailscaleIPs") or []:
            try:
                if ipaddress.ip_address(addr) == ip:
                    matched = True
                    break
            except ValueError:
                pass
        if matched:
            break
        for cidr in node.get("AllowedIPs") or []:
            try:
                if ip in ipaddress.ip_network(cidr, strict=False):
                    matched = True
                    break
            except ValueError:
                pass
        if matched:
            break
else:
    bare = target.split('.', 1)[0]
    for node in nodes:
        names = set()
        hn = node.get("HostName")
        if isinstance(hn, str):
            hn = hn.strip().rstrip('.').lower()
            names.add(hn)
            names.add(hn.split('.', 1)[0])
        dns = node.get("DNSName")
        if isinstance(dns, str):
            dns = dns.strip().rstrip('.').lower()
            names.add(dns)
            names.add(dns.split('.', 1)[0])
        if target in names or bare in names:
            matched = True
            break

sys.exit(0 if matched else 1)
PY
