#!/usr/bin/env bash
# The scorecard: clm on a fake home with a known answer (docs/scorecard.md).
#
#   scripts/scorecard/run.sh          the trap test; exits 1 when clm picks a trap or undo fails
#   scripts/scorecard/run.sh --real   previews of the real home (slow, heavy I/O), totals only
#
# clm cleans only the fake home, which has its own Trash. Everything lives in one temp folder, the only thing this
# script deletes. `clm duplicates` is gated too (a trap it offers, a wrong keeper or a group with no keeper fails the
# run) when the CLI has that command; today it is the usual "not built" skip.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
here="$root/scripts/scorecard"
mode="${1:-}"
case "$mode" in "" | --real) ;; *) echo "usage: run.sh [--real]" >&2; exit 2 ;; esac

(cd "$root" && swift build -c release --product clm >&2)
clm="$(cd "$root" && swift build -c release --show-bin-path)/clm"

# Not $TMPDIR: the home under test must not sit inside a temp folder the rules clean.
work="$(mktemp -d /private/tmp/clm-scorecard.XXXXXX)"
touch "$work/.clm-scorecard"
cleanup() {
  # The process traphome.py left open in an agent worktree (the "open in a terminal" trap).
  if [ -f "$work/holders.pid" ]; then kill "$(cat "$work/holders.pid")" 2>/dev/null || true; fi
  case "$work" in
    /private/tmp/clm-scorecard.??????) [ -f "$work/.clm-scorecard" ] && rm -rf "$work" ;;
  esac
}
trap cleanup EXIT

echo "clm $(git -C "$root" rev-parse --short HEAD) · macOS $(sw_vers -productVersion) · $(date +%F)"

# `clm duplicates`, list-only. A delete flag is refused. Output stays under $work.
run_duplicates() {
  local home="$work/home" toolhome="$work/toolhome" dup="$work/dupe-out"
  mkdir -p "$toolhome" "$work/xdg" "$work/tmp" "$dup"

  # Every command here sees the fake home only: never the real HOME, even for --help.
  local -a senv=(env -i PATH="$PATH" HOME="$toolhome" TMPDIR="$work/tmp"
    XDG_CONFIG_HOME="$work/xdg" XDG_CACHE_HOME="$work/xdg" CLM_HOME="$home" LC_ALL=C)
  sealed() { "${senv[@]}" "$@"; }

  list_only() {
    local name="$1" arg pid i=0 rc=0
    shift
    for arg in "$@"; do
      case "$arg" in
        -d|--delete|--delete-method|--remove|--force|-N|--noprompt|--yes)
          echo "duplicates: refusing $arg for $name" >&2
          echo "refused $arg" > "$dup/$name.status"
          return 0
          ;;
      esac
    done
    # It starts in the work folder: the worktree sits in the real home.
    (cd "$work" && "${senv[@]}" "$@") >"$dup/$name.out" 2>"$dup/$name.err" &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1))
      if [ "$i" -gt 180 ]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        echo "timed out" > "$dup/$name.status"
        return 0
      fi
      sleep 1
    done
    wait "$pid" || rc=$?
    # The exit code is kept: a crash with no output must not read as "found nothing".
    echo "ran $rc" > "$dup/$name.status"
  }

  # Runs sealed, on the fake home only (CLM_HOME). Besides Downloads, Desktop and Documents it is handed the
  # folders that hold the library and app traps, as a user adding them would: they must still offer nothing.
  sealed "$clm" --help >"$dup/clm.top" 2>&1 || true
  if grep -qw duplicates "$dup/clm.top"; then
    sealed "$clm" duplicates --help > "$dup/clm.help" 2>&1 || true
    if grep -q -- '--folder' "$dup/clm.help"; then
      # LibLink is a link into ~/Library and "downloads" another spelling of Downloads: both must be refused.
      list_only clm "$clm" duplicates --json --folder "$home/Pictures" --folder "$home/Music" --folder "$home/Applications" \
        --folder "$home/LibLink" --folder "$home/downloads"
    else
      list_only clm "$clm" duplicates --json
    fi
  else
    echo "not built" > "$dup/clm.status"
  fi
}

score_rc=0
dup_rc=0
if [ "$mode" = --real ]; then
  python3 "$here/score.py" "$work" --clm "$clm" --rules "$root/Rules" --real || score_rc=$?
else
  python3 "$here/traphome.py" "$work"
  run_duplicates
  python3 "$here/duplicates.py" "$work" || dup_rc=$?
  python3 "$here/score.py" "$work" --clm "$clm" --rules "$root/Rules" || score_rc=$?
fi
if [ "$score_rc" -ne 0 ]; then exit "$score_rc"; fi
exit "$dup_rc"
