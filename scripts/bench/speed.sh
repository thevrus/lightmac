#!/usr/bin/env bash
# Cold scan, then rescan, timed.
#
#   scripts/bench/speed.sh                 the fixture (3 runs, median); never touches the real home
#   scripts/bench/speed.sh --real          the real home only, once, with explicit consent
#   scripts/bench/speed.sh --no-wait       do not wait for load average < 3
#
# The real home is read only with --real, once, and only while the 1-minute load average
# is under 3. If it stays higher, that run is skipped and the load is printed. --real parks the
# saved index files and puts them back; if putting them back fails they are kept and their folder
# is printed, never deleted. `sudo` is a stub that fails in every mode, `brew` also on the fixture.
# Cold scan and rescan must report the same item count and bytes, or the run exits 1. Nothing here deletes a user
# file: clm is scan or clean --dry-run. This script never installs.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
mode=fixture
wait_load=1
for arg in "$@"; do
  case "$arg" in
    --fixture) mode=fixture ;;
    --real) mode=real ;;
    --no-wait) wait_load=0 ;;
    *) echo "usage: speed.sh [--fixture|--real] [--no-wait]   (real home only with --real)" >&2; exit 2 ;;
  esac
done

real_home="$(python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')"
orig_tmpdir="${TMPDIR-}"
work="$(mktemp -d /private/tmp/clm-bench.XXXXXX)"
touch "$work/.clm-scorecard"
tsv="$work/results.tsv"
: >"$tsv"
bench_fail=0
# `sudo` fails in every mode, whatever a tool tries. It stays first on PATH for the whole run.
stubs="$work/stubs"
mkdir -p "$stubs"
printf '#!/bin/sh\nexit 1\n' >"$stubs/sudo"
chmod +x "$stubs/sudo"
export PATH="$stubs:$PATH"
orig_path="$PATH"
park=""
keep_work=0
index_dir="$real_home/Library/Application Support/clmfm"
# Puts the parked real-home files back. A file that cannot be moved back stays parked, and the
# folder is printed: nothing the user owned is deleted. A file that was never there is removed
# only because the scan made it.
restore_real() {
  local d="$index_dir" f
  if [ -z "$park" ]; then return 0; fi
  mkdir -p "$d" || true
  for f in index.json brew-cleanup.json journal-marker; do
    if [ -f "$park/$f.had" ]; then
      if [ -f "$park/$f" ] && ! mv -f "$park/$f" "$d/$f"; then
        keep_work=1
        echo "RESTORE FAILED: your saved $f is kept at $park/$f; copy it to $d/$f" >&2
      fi
    elif [ -f "$park/$f.none" ]; then
      rm -f "$d/$f"
    fi
  done
  if [ "$keep_work" -eq 0 ]; then park=""; fi
}
cleanup() {
  restore_real || keep_work=1
  if [ "$keep_work" -eq 1 ]; then
    echo "kept $work (saved index files are inside $park)" >&2
    return 0
  fi
  case "$work" in
    /private/tmp/clm-bench.??????) [ -f "$work/.clm-scorecard" ] && rm -rf "$work" ;;
  esac
}
trap cleanup EXIT

load1() {
  uptime | python3 -c 'import sys; t=sys.stdin.read(); print(t.split("load averages:")[-1].split("load average:")[-1].replace(","," ").split()[0])'
}

echo "building clm (release)" >&2
(cd "$root" && swift build -c release --product clm >&2)
clm="$(cd "$root" && swift build -c release --show-bin-path)/clm"

# Only these commands run. A delete flag is refused even if a caller is edited later.
run_timed() {
  local surface="$1" tool="$2" phase="$3"
  shift 3
  local a
  local joined=" $* "
  for a in "$@"; do
    case "$a" in
      --yes | --force | -D | --all | --remove | --zap | --prune | uninstall | optimize | slim | purge | gc | free)
        echo "refusing preview: $*" >&2
        exit 2
        ;;
    esac
  done
  if [[ "$joined" == *" clean "* && "$joined" != *" --dry-run "* ]]; then
    echo "refusing clean without --dry-run: $*" >&2
    exit 2
  fi
  local out="$work/out.txt" err="$work/err.txt"
  set +e
  /usr/bin/time -l "$@" >"$out" 2>"$err"
  local rc=$?
  set -e
  local secs rss
  secs="$(awk '$2 == "real" { print $1; exit }' "$err")"
  rss="$(awk '/maximum resident set size/ { print $1; exit }' "$err")"
  secs="${secs:-0}"
  rss="${rss:-0}"
  local journal
  journal="$(awk '/journal:|walk / { gsub(/^[ \t]+/, ""); line = (line ? line " | " : "") $0 } END { print line }' "$err")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$surface" "$tool" "$phase" "$secs" "$rss" "$rc" "$journal" >>"$tsv"
  if [ "$rc" -ne 0 ]; then
    echo "$tool $phase exited $rc" >&2
    tail -c 400 "$err" >&2 || true
  fi
  printf '%s\n' "$journal"
}

# Bytes the one-click plan would take, from a clm scan report (junk + cold + idle).
clm_bytes() {
  python3 -c 'import json,sys
r=json.load(open(sys.argv[1]))
auto={"junk","cold","idle"}
print(sum(i["measure"]["bytes"] for i in r["items"] if i.get("tier") in auto))' "$1"
}

# Drop the index the cold scan is about to rebuild. The real home's copy is parked, not deleted.
clear_index() {
  local home="$1"
  local d="$home/Library/Application Support/clmfm"
  rm -f "$d/index.json" "$d/brew-cleanup.json"
}

park_user_index() {
  local home="$1"
  local d="$home/Library/Application Support/clmfm"
  mkdir -p "$d"
  if [ -n "$park" ]; then
    # Later runs: drop only what the scans wrote; the originals are already parked.
    rm -f "$d/index.json" "$d/brew-cleanup.json"
    return 0
  fi
  park="$work/park"
  mkdir -p "$park"
  local f
  for f in index.json brew-cleanup.json journal-marker; do
    if [ -f "$d/$f" ]; then
      mv "$d/$f" "$park/$f"
      touch "$park/$f.had"
    else
      touch "$park/$f.none"
    fi
  done
}

# The cold scan and the rescan must find the same things. A rescan that drops or invents items
# is a wrong answer, however fast.
same_scan() {
  python3 -c 'import json,sys
def total(p):
    r = json.load(open(p))
    return len(r["items"]), sum(i["measure"]["bytes"] for i in r["items"])
a, b = total(sys.argv[1]), total(sys.argv[2])
print("cold %d items %d bytes, rescan %d items %d bytes" % (a + b))
sys.exit(0 if a == b else 1)' "$1" "$2"
}

clm_cold_rescan() {
  local surface="$1" home="$2" runs="$3"
  local i journal cmp
  for i in $(seq 1 "$runs"); do
    if [ "$surface" = real ]; then park_user_index "$home"; else clear_index "$home"; fi
    journal="$(run_timed "$surface" clm cold env CLM_TRACE=1 "$clm" scan --json)"
    cp "$work/out.txt" "$work/clm-$surface-cold.json"
    echo "clm cold $surface: $journal" >&2
    journal="$(run_timed "$surface" clm rescan env CLM_TRACE=1 "$clm" scan --json)"
    cp "$work/out.txt" "$work/clm-$surface-rescan.json"
    echo "clm rescan $surface: $journal" >&2
    if cmp=$(same_scan "$work/clm-$surface-cold.json" "$work/clm-$surface-rescan.json" 2>&1); then
      echo "clm $surface scan results agree: $cmp" >&2
    else
      echo "FAIL clm $surface: cold scan and rescan disagree (${cmp:-unreadable result})" >&2
      bench_fail=1
    fi
  done
  if [ -f "$work/clm-$surface-cold.json" ]; then
    echo "$surface clm junk_bytes $(clm_bytes "$work/clm-$surface-cold.json")" >>"$work/bytes.txt"
  fi
}

fixture() {
  echo "building the trap-home fixture" >&2
  python3 "$root/scripts/scorecard/traphome.py" "$work"
  local home="$work/home"
  echo "trap previews (no clean)" >&2
  python3 "$root/scripts/scorecard/score.py" "$work" --clm "$clm" --rules "$root/Rules" --preview-only \
    >"$work/score.txt" || true
  cat "$work/score.txt"

  export HOME="$home" CLM_HOME="$home" CLM_ISOLATED=1 CLM_RULES="$root/Rules"
  export TMPDIR="$work/tmp"
  mkdir -p "$TMPDIR"
  echo "fixture load=$(load1)" >>"$work/bytes.txt"
  # sudo (already) and brew cannot run here.
  local fstubs="$work/fixture-stubs"
  mkdir -p "$fstubs"
  printf '#!/bin/sh\nexit 1\n' >"$fstubs/brew"
  chmod +x "$fstubs/brew"
  export PATH="$fstubs:$stubs:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

  clm_cold_rescan fixture "$home" 3

  export PATH="$orig_path"
  if [ -n "$orig_tmpdir" ]; then export TMPDIR="$orig_tmpdir"; else unset TMPDIR; fi
  unset CLM_HOME CLM_ISOLATED
  export HOME="$real_home"
}

wait_until_idle() {
  local load deadline=$((SECONDS + 900))
  load="$(load1)"
  if [ "$wait_load" -ne 1 ]; then
    echo "load $load (--no-wait)" >&2
    return 0
  fi
  while ! python3 -c 'import sys; sys.exit(0 if float(sys.argv[1]) < 3 else 1)' "$load"; do
    echo "load $load >= 3, waiting" >&2
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "LOAD_HIGH $load" >&2
      return 1
    fi
    sleep 20
    load="$(load1)"
  done
  echo "load $load < 3" >&2
}

real_home_once() {
  local load
  load="$(load1)"
  if ! python3 -c 'import sys; sys.exit(0 if float(sys.argv[1]) < 3 else 1)' "$load"; then
    if [ "$wait_load" -eq 1 ]; then
      echo "REAL_HOME skipped: 1-minute load average $load (wanted < 3)" >&2
      echo "real skipped load=$load" >>"$work/bytes.txt"
      return 0
    fi
  fi
  echo "real home load=$load" >&2
  echo "real load=$load" >>"$work/bytes.txt"

  unset CLM_HOME CLM_ISOLATED CLM_NO_INDEX || true
  export HOME="$real_home" CLM_RULES="$root/Rules" PATH="$orig_path"
  if [ -n "$orig_tmpdir" ]; then export TMPDIR="$orig_tmpdir"; else unset TMPDIR; fi
  clm_cold_rescan real "$real_home" 1
  # One-click bytes. Dry-run is the default; --dry-run keeps it that way. Restores the parked index after.
  env CLM_RULES="$root/Rules" "$clm" clean --dry-run --json >"$work/clm-real-plan.json"
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print("real clm plan_bytes", sum(i["measure"]["bytes"] for i in r.get("items") or []))' \
    "$work/clm-real-plan.json" >>"$work/bytes.txt"
  restore_real

}

echo "commit $(git -C "$root" rev-parse --short HEAD) · $(date +%F) · macOS $(sw_vers -productVersion)" 
echo "load at start: $(load1)"
if ! wait_until_idle; then
  echo "idle wait ended; fixture still runs, real home does not" >&2
  wait_load=0
  if [ "$mode" != real ]; then fixture; fi
  load1 | awk '{print "real skipped load="$1}' >>"$work/bytes.txt"
else
  if [ "$mode" != real ]; then fixture; fi
  if [ "$mode" != fixture ]; then real_home_once; fi
fi

python3 - "$tsv" "$work/bytes.txt" <<'PY'
import sys
from collections import defaultdict
tsv, extra = sys.argv[1], sys.argv[2]
rows = []
for line in open(tsv):
    p = line.rstrip("\n").split("\t")
    if len(p) < 6:
        continue
    surface, tool, phase, secs, rss, rc = p[:6]
    journal = " ".join(p[6:])
    rows.append((surface, tool, phase, float(secs), int(float(rss)), int(rc), journal))

def median(xs):
    xs = sorted(xs)
    return xs[(len(xs) - 1) // 2]

groups = defaultdict(list)
for r in rows:
    groups[(r[0], r[1], r[2])].append(r)

print("\n# median of wall time and peak RSS")
print("surface\ttool\tphase\tn\tseconds\trss_mb\tfailures\tjournal")
for key in sorted(groups):
    g = groups[key]
    secs = median([r[3] for r in g])
    rss = median([r[4] for r in g])
    bad = sum(r[5] != 0 for r in g)
    journal = g[-1][6]
    print("%s\t%s\t%s\t%d\t%.1f\t%.1f\t%d\t%s" % (key[0], key[1], key[2], len(g), secs, rss / 1e6, bad, journal))

print("\n# once")
try:
    print(open(extra).read())
except FileNotFoundError:
    pass
PY

if [ "$bench_fail" -ne 0 ]; then
  echo "SPEED: FAIL (a cold scan and its rescan disagree)"
  exit 1
fi
echo "SPEED: PASS (cold scan and rescan agree)"
