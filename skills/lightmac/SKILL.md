---
name: lightmac
description: Free disk space on a Mac with the `clm` command line (LightMac). Use when the user asks what is using their disk, wants caches or leftovers cleaned, or asks about apps, startup items or Mac health. Everything is read-only until the user agrees; removals go to the Trash and can be undone.
---

# LightMac (`clm`)

`clm` finds what can be cleaned on this Mac and moves it to the Trash with a journal, so every clean can be undone.
With `--json`, or when piped, it never asks a question. (`clm clean` typed by a person in a terminal asks y/N. That question is the user's: never answer it for them.) Reading some folders can also make macOS show its own permission window.
Pass `--json` for output meant for a program: keys are sorted and nothing else is printed on stdout.
When stdout is piped, JSON is the default (`clm completion` always prints its script). Dates are ISO 8601 in UTC, sizes are bytes.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | OK. An explicit `--dry-run` also exits 0, and so does a command with nothing to do (every app already installed or up to date). |
| 1 | Error: the command could not do its job, or did only part of it. A name that is not in Homebrew's catalog or list of services is 1 too. |
| 2 | Refused, or it needs the user's yes first. Nothing was moved. A name that is not a name at all (an option, a tap, a path) is 2. |
| 64 | Usage error: unknown flag or missing or invalid argument (ArgumentParser's own code). |

With `--json` (or piped output) every failure prints `{"error": {"exitCode", "kind", "message"}}` on stderr and nothing else there. `kind` is `usage`, `refused` or `error`.
stdout is then empty, with two exceptions that print their JSON on stdout as well:

- `clm clean`, `clm leftovers clean`, and every command under "through Homebrew" below, prints the plan and exits 2 without `--dry-run` or `--yes` (`clm leftovers clean` exits 0 when nothing would move and nothing is kept).
- A `clm clean --yes`, `clm leftovers clean --yes` or `clm undo` (or a Homebrew command with `--yes`) that did only part of the work prints its result and exits 1. Read `failed` in it: each entry has a `path` (for Homebrew an `id`) and a `reason`.

## Commands that only read

- `clm capabilities --json` lists every action of this copy: its command, its inputs as a JSON Schema, whether it `reads` or `changes`, what only the app does (`appOnly`) and what is not built yet (`planned`). Read it when you are not sure a command exists.
- `clm scan --json` scans the home folder (slow, heavy disk use) and saves an index. Items carry a tier: `junk`, `cold`, `idle`, `hot`, `review`, `protected`. `fullDiskAccess: false`, here and in a clean's plan, means macOS kept some folders from this process: tell the user there may be more, and that the terminal app needs Full Disk Access in System Settings > Privacy & Security.
- `clm leftovers list --json` lists what deleted apps left behind, by app. `preselected` items have strong proof; what is in `kept` stays, with its reason.
- `clm updates list --json` lists apps with a newer version. `clm updates list --dry-run <app> --json` gives the exact update command and runs nothing.
- `clm uninstall --list --json` lists installed apps. `clm uninstall <app> --dry-run --json` shows what removing one would take. `clm uninstall` never removes anything.
- `clm store list --json` lists the app collections with a line on why each app is there. `clm store info <name> --json` describes one app of Homebrew's catalog by its exact name (`token`): version, homepage, whether it is installed.
- `clm setup --list --json` lists the new-Mac app groups. It installs nothing.
- `clm ask "<question>" --json` answers a question about the disk on this Mac.
- `clm completion zsh` (or `bash`, `fish`) prints a shell completion script.

## Commands that change something

- `clm clean --dry-run --json` shows the plan and moves nothing. It prints `kind`, `planId`, `apply` (the exact command to run once the user agreed), `plan`, `count`, `totalBytes`, `items` (what would move), `refused` (what stays and why) and `approveBefore`. Plans: `--plan quick`, `--plan stale` (default), `--plan deep`. `--pick <path>` adds one item by the `path` that `clm scan --json --min-mb 0` gives it; a path that is not in the scan is an error. Protected items never go: a picked one is listed in `refused`.
- `clm clean --yes --approved <planId> --json` moves that plan to the Trash and nothing more. Each item is checked again: one that is new since the plan is in `skipped`, one that changed or could not be moved is in `failed`. An id works once, for an hour, and only with the same `--plan` and `--pick`. Without an id, `--yes` is refused (2).
- `clm leftovers clean --dry-run --json` plans moving what deleted apps left behind: the `preselected` items of `clm leftovers list --json`, often only a few. `--app <identifier>` adds all that one deleted app left, `--all` every listed item nothing holds, `--pick <path>` one item. Use these only for apps the user says are gone: a name is the only proof for such items. What is `held` or in `kept` never goes. What is `unsure` (its app is still in the Trash, or that could not be checked) goes only with `--pick`. The plan has the same keys as a clean's, and `arguments`. No `planId` means nothing would move. Show it to the user by app.
- `clm leftovers clean --yes --approved <planId> --json` moves that plan to the Trash, once, within an hour, with the same `--app`, `--all` and `--pick`. Each item is checked again: one whose app came back or that changed is in `failed`, a new one in `skipped`.
- `clm undo <id>` puts back what a clean moved. The id is the `id` of the `--yes` result (absent when nothing moved). It prints `restored` and `failed`; it never overwrites, so an item whose place is taken stays in the Trash.

## Deleting files while you work

- `clm trash <path>...` is what you run in place of `rm`, for a file or folder your own work needs gone. It takes `-r` and `-f`, so `rm -rf dist` becomes `clm trash -rf dist`. The paths go to the Trash; nothing is deleted. It shows no plan first: you name every path. The result has `id`, `moved`, `failed`, `undo` (the exact command that puts everything back) and `note`.
- Exit 0: all of it moved. Exit 1: some moved, some stayed. Exit 2: nothing moved. Each entry of `failed` has a `path` and a `reason`. A path stays when LightMac never cleans it: Documents, Desktop, Pictures and the like, keys such as `~/.ssh`, anything outside the home folder, a file a program has open, a link. Leave it where it is, tell the user which path and why, and do not delete it another way.
- Files under `/tmp` and macOS's own temporary folders are the exception: `rm` with their full path is fine.
- `clm undo <id>` puts back what a `clm trash` moved, as for a clean.
- `clm guard --agent claude` (or `codex`, `cursor`) is the hook that enforces this: the agent calls it before each shell command, and it stops `rm`, `find -delete` and `git clean -f` with a line that says to use `clm trash`. It only reads the command. When every path is in a place `clm trash` never takes, it does not send you there: the user is asked whether the delete may go ahead (in Codex, you are told to leave the files to the user). `clm guard --agent <name> --setup` prints the lines to add to the agent's hook file; it changes no file.

## Commands that change something through Homebrew

They work like `clean`: the command without `--yes` changes nothing, shows the plan and exits 2 (0 with `--dry-run`). The plan has `planId`, `subjects` (what it acts on), `refused`, `notes` (what the user should know, such as which apps lose their connection) and `apply`, the exact command to run once the user agreed. The same command with `--yes --approved <planId>` does it once, within an hour, with the same names; never `--yes` alone. The result has `done`, `failed` and `skipped`, each entry with an `id`; any `failed` exits 1. "Homebrew is busy" (1) does not spend the id: wait and run it again.

- `clm install <name>...` installs apps by their exact `token` from `clm store`. Already installed ones are in `refused`, and when that is all of them it exits 0. An app another one needs is in `subjects` too, before it, with `neededBy`. An app that needs a command line tool (a Homebrew formula) is refused with that reason: clm never installs one. That includes an app whose download is an archive Homebrew opens with such a tool (`.7z`, `.rar`, `.sit` and a few more), unless the tool is already installed; the download itself is checked again before it is opened, and such an app then ends in `failed`. The yes needs Homebrew's catalog as it is that moment: offline it fails, changes nothing, and the plan still works. It installs the newest version there is; `versionNow` in the result says when that is not the one in the plan. A name that is not in the catalog exits 1 and changes nothing.
- `clm updates install <app>...` or `clm updates install --all` updates apps Homebrew installed. Open apps are in `refused`: the user has to quit them first. So is an app whose newest version needs a command line tool, or another app that is not installed (install that one first), and one that was installed from another tap than Homebrew's own. One already up to date is in `refused` with that reason, and exits 0 when that is all.
- An app that needs an administrator password fails with that reason. Tell the user to install or update it in the LightMac app. `--progress` prints one line of JSON per app on stderr. Stopping the command ends a download; an app being put in place is finished first.

## Safe order

1. `clm scan --json` once, so there is a saved index. Tell the user it reads the whole home folder.
2. `clm clean --dry-run --json`, with `--plan` and `--pick` if the user asked for them. Keep the `planId`. If `count` is 0, say there is nothing to clean and stop.
3. Show the user the total and every item in `items`, with its size, in plain words. If the list is too long for that, show the biggest and say clearly how many more there are and what they add up to ("and 41 smaller items, 1.2 GB together"), and offer the full list. Say what matters in `refused`. Wait for their answer.
4. Only after they agree to that plan, run `clm clean --yes --approved <planId> --json` with the same `--plan` and `--pick`. Keep the `id` from the result.
5. Tell them what moved, and every item in `failed` with its reason. Exit 1 here means some of it did not move. What is in `skipped` was never approved: to clean it, start again at step 2.
6. If anything looks wrong, or they ask, run `clm undo <id>`.

If step 4 exits 2, the id is too old, already used or does not match. Nothing moved. Go back to step 2 and show the new plan; the earlier yes does not cover it. The same goes when the user wants a different plan or a change to this one.

## Never

- Never run `clm clean --yes` or `clm leftovers clean --yes` before the user has seen that exact plan and said yes to it in this conversation, and never with the id of another plan.
- Never use `rm`, `mv` or Finder to remove what `clm` lists; only `clm` moves things, and it keeps the journal that makes Undo work.
- Never use `clm trash` to clean the Mac or free space: that is `clm clean`, with a plan the user agreed to. `clm trash` is only for files your own task needs gone.
- Never pass `--pick` for a path the user did not name, or `--app` or `--all` to `clm leftovers clean` unless the user said those apps are gone.
- Never treat an item in the `hot`, `review` or `protected` tier as free to take; they are never cleaned by tier.
- Never run any `--yes` command under "through Homebrew" before the user has seen that exact plan and its `notes` and said yes to it. Never run `brew` or `sudo` yourself to get around a refusal or a failure.
- Never set `CLM_HOME`, `CLM_ISOLATED` or `CLM_NO_INDEX`: they are for tests, and with the real home they make every move refuse.
- Never retry a refused (2) command with `--yes` on your own.
