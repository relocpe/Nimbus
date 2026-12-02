#!/bin/sh
# Rewrites the built-in IP lists in macos/Payload/default-lists/ from the IPv4 prefixes an AS announces (RIPEstat):
#   ipset-discord.txt  AS49544 (i3D.net), where Discord's voice and stream servers live (66.22.192.0/18 and friends).
#                      The always-on Discord profile uses it, and the game filter leaves it alone.
#   ipset-valve.txt    AS32590 (Valve): Steam and CS2 servers. Never touched by any profile, so game traffic keeps its latency.
# Usage: tools/update-ipsets.sh [discord|valve]   (no argument: both)
# Needs curl and python3. Only touches those files.
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
LISTS="$ROOT/macos/Payload/default-lists"
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT

update() {
    NAME=$1
    ASN=$2
    curl -fsS --max-time 60 "https://stat.ripe.net/data/announced-prefixes/data.json?resource=$ASN" -o "$TMP"
    python3 - "$TMP" "$LISTS/ipset-$NAME.txt" <<'PY'
import ipaddress
import json
import sys

src, dst = sys.argv[1], sys.argv[2]
with open(src) as f:
    prefixes = json.load(f)["data"]["prefixes"]
nets = [ipaddress.ip_network(p["prefix"]) for p in prefixes if ":" not in p["prefix"]]
merged = sorted(ipaddress.collapse_addresses(nets))
if len(merged) < 10:
    sys.exit("refusing to write: only %d prefixes came back" % len(merged))
with open(dst, "w") as f:
    for n in merged:
        f.write(str(n) + "\n")
print("%d prefixes written to %s" % (len(merged), dst))
PY
}

case "${1:-all}" in
    discord) update discord AS49544 ;;
    valve) update valve AS32590 ;;
    all) update discord AS49544; update valve AS32590 ;;
    *) echo "usage: $0 [discord|valve]" >&2; exit 2 ;;
esac
