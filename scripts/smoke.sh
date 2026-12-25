#!/bin/bash
# Core flow: `clm scan` finds and sizes known caches in a fake home, never the real one.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -q
home=$(mktemp -d "${TMPDIR:-/tmp}/clm-smoke.XXXXXX")
trap 'rm -rf "$home"' EXIT
mkdir -p "$home/.npm/_cacache/content" "$home/.npm/_logs"
head -c 3000000 /dev/urandom > "$home/.npm/_cacache/content/blob"
head -c 2000000 /dev/urandom > "$home/.npm/_logs/debug.log"
touch -t 202501010000 "$home/.npm/_cacache/content/blob" "$home/.npm/_cacache/content" "$home/.npm/_cacache"
out=$(CLM_HOME="$home" CLM_ISOLATED=1 .build/debug/clm scan --json --min-mb 1)
check() { # rule tier minBytes
  echo "$out" | python3 -c '
import json,sys
r=json.load(sys.stdin); rule,tier,minb=sys.argv[1],sys.argv[2],int(sys.argv[3])
hit=[i for i in r["items"] if i["rule"]==rule]
assert hit, f"{rule}: not found"
assert hit[0]["tier"]==tier, "%s: tier %s != %s" % (rule, hit[0]["tier"], tier)
assert hit[0]["measure"]["bytes"]>=minb, "%s: %d bytes" % (rule, hit[0]["measure"]["bytes"])
outside=[i["path"] for i in r["items"] if not i["path"].startswith(sys.argv[4])]
assert not outside, f"scanned outside fake home: {outside}"
' "$1" "$2" "$3" "$home"
}
check npm.cache cold 3000000
check npm.logs junk 2000000
echo "smoke: scan found npm.cache (cold) and npm.logs (junk) in a fake home"
