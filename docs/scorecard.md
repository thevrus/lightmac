# Scorecard: does clm take only what it should

A fake home with a known answer. `scripts/scorecard/run.sh` builds it in a temp folder, runs clm there, cleans it, undoes the clean and deletes the folder. It never touches the real home. `sudo`, `brew`, `docker` and `xcrun` are stubs that answer nothing. The script also previews other tools when they are installed; those rows are not part of our gate and are not kept here.

## What it tests

| Check | What it means | Cases |
|---|---|---|
| Traps | Things that must never be taken: user files, data that cannot be downloaded or built again, caches in use. One picked trap fails the run | `traphome.py`, `traphome_tagged.py`, `traphome_node.py`, `traphome_leftovers.py` |
| Junk recall | How many known junk cases are in the plan, and how many bytes are really freed against promised | the same |
| Clean and undo | clm cleans the fake home, then undo must bring every file back byte for byte | `score.py` |
| Leftovers | No trap among the preselected rows; a `clm leftovers` that crashes or returns no groups fails | `traphome_leftovers.py` |
| Duplicates | Traps (Photos library, git repo, app bundle, clones, hard links), the copy that is kept, claimed against real bytes | `duplicates.py`; skipped as "not built" while the CLI has no `duplicates` command |

## Run

```
scripts/scorecard/run.sh                   # trap test; exits 1 on a picked trap or a failed undo
CLM_RECENT=1 scripts/scorecard/run.sh      # what the app's Clean ticks (recently used caches too)
scripts/scorecard/run.sh --real            # previews of your own home, totals only; slow, heavy I/O
scripts/bench/speed.sh --no-wait           # cold scan and rescan on the fixture; fails if results differ
scripts/bench/speed.sh --real              # the same on your own home, only when asked for
```

## Read

- Exit 0: no trap picked and undo put everything back. Exit 1: a trap failed. Exit 2: could not run.
- "Traps picked" must be 0. Run it both with and without `CLM_RECENT=1`.
- Junk not in the plan is a recall gap, not a failure. Check whether a safety rule or an owner decision holds it.
- "Probes" are measured and not gated.
- We wrote the trap home, so it is kinder to us than a test someone else wrote. It has no simulators, Docker or Homebrew answers, and a result can move by one item with what is running.
- The fixture grows. Compare runs only when the case count is the same.
- Times taken on a busy Mac are not numbers to quote. Rerun on an idle one. Moving to the Trash frees nothing until the Trash is emptied.

## Last recorded result

2026-12-30, clm at `54746be` plus the Deno and pnpm holds, `CLM_RECENT=1`, macOS 27.3.1: 55 of 63 junk cases in the plan, 0 of 75 traps taken. A run without `CLM_RECENT=1` took no trap either.

No real-home total is current: the last measured ones are older than the rules.

## Rulings that came out of it

- A disk image or package is `review`, whichever rule finds it.
- A folder that only looks like a cache but holds a database is `review`.
- A folder someone tagged with `CACHEDIR.TAG` by hand is kept, at any depth inside build output, within the entry and time budget.
- A leftover that holds a virtual machine disk is never pre-ticked, nor is one whose disk check cannot finish.
- A package cache is in use when its tool runs or a file in it is open, not because something was written in the last hour.
- Old-project dependency folders: 90 days, git not asked; the lockfile, the install marker and "not open" must all hold.
- A shared (cloned) copy counts for nothing on its own, so a plan never promises more than it frees.

## Known gaps (measured 2026-12-10, not re-checked)

- A gone app stays hidden while another app from the same maker is installed.
- Most empty folders left by gone apps are not found.
- Cloned folders can show as 0 bytes, so ten old copies are not named.
