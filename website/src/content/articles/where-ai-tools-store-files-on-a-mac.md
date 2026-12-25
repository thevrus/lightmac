---
title: "Where Claude Code, Codex and Cursor store files on a Mac"
description: "Claude Code keeps chats in ~/.claude/projects, Codex uses ~/.codex, Ollama ~/.ollama/models. Sizes from one Mac, and what each tool deletes by itself."
date: 2026-12-23
---

Claude Code keeps chats in `~/.claude/projects` and Codex in `~/.codex`. The Cursor editor keeps them in `~/Library/Application Support/Cursor`. Local models have their own folders, such as `~/.ollama/models` for Ollama. Finder hides all of these by default. On our Mac, Ollama's models took 46 GB and Claude Code's chats 12 GB.

To measure yours, paste this into Terminal. It only reads:

```
du -sh ~/.claude ~/.codex ~/.cursor ~/.ollama ~/.lmstudio ~/.cache/huggingface ~/Library/Application\ Support/Claude ~/Library/Application\ Support/Cursor
```

A folder you do not have prints "No such file or directory". That is fine.

## What can I delete, and what comes back?

Models and build output come back. Chats and unsaved work do not.

| Folder | What it holds | If you delete it |
| --- | --- | --- |
| `~/.claude/projects` | Claude Code chats, and its memory of each project | Gone for good |
| `~/.claude/settings.json`, `skills/`, `plugins/` | Your setup | Gone. Keep it |
| `~/Library/Application Support/Claude` | The Claude desktop app's files | Clear it from inside the app |
| `~/.codex` | Codex chats, sign-in and settings | Chats are gone. Keep `config.toml` |
| `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` | Cursor editor chats | Gone for good. Shrink it from inside Cursor |
| `~/.cursor/chats`, `projects`, `snapshots` | Cursor agent transcripts and saved states | Gone for good |
| `~/.cursor/extensions` | Extensions | You install them again |
| Worktrees | Second copies of your projects | Build output comes back. Unsaved work does not |
| `~/.ollama/models`, `~/.lmstudio/models`, `~/.cache/huggingface/hub` | Downloaded models | You download them again |

## Where does Claude Code store its chats?

In `~/.claude/projects`, one folder per project and one `.jsonl` file per session. On our Mac in December 2026 that was 12 GB across 266 project folders, out of 13 GB for all of `~/.claude`.

Claude Code tidies this folder itself. [Its guide](https://code.claude.com/docs/en/claude-directory) says it deletes sessions older than 30 days, and the setting `cleanupPeriodDays` changes that number. We checked: none of our 1,078 session files was older. So those 12 GB are about one month of work.

Some things stay longer:

- Sessions you started or last continued in the Claude desktop app stay at any age, unless you set `desktopSessionCleanupPeriodDays`.
- `history.jsonl`, the list of prompts you typed, stays until you delete it.
- `memory/`, inside each project's folder, is what Claude noted about that project. It stays too.

To clear one project, look first:

```
claude purge ~/work/my-project --dry-run
```

Without `--dry-run`, it shows the same plan and asks before it deletes. The project's memory goes with the chats, and there is no undo.

Size is not the only reason to look. The files are plain text, and they hold whatever a tool read or printed during a session. If a command printed a password, the password is in there.

## Where does the Claude desktop app store its files?

In `~/Library/Application Support/Claude`. Ours was 1.2 GB: 639 MB of downloaded Claude Code versions, 384 MB in `claude-code-vm`, and 155 MB of local agent sessions.

Clear this one from inside the app. In November 2026 Lydia Hallie of Anthropic [showed a `/storage` view](https://x.com/lydiahallie/status/2118045439803195567) that lists what Claude uses and can clear inactive tasks and unused worktrees.

## Where does Codex store its chats?

In `~/.codex`, or wherever `CODEX_HOME` points. Full sessions are in its `sessions` and `archived_sessions` folders. A separate file, `history.jsonl`, is the one [the Codex documentation](https://learn.chatgpt.com/docs/config-file/config-advanced) describes: `history.max_bytes` limits its size, and `persistence = "none"` turns it off. That page does not mention the two session folders.

We have not used Codex enough on this Mac to give you a useful size. Run the command above for yours.

## Where does Cursor store its chats?

The editor keeps them in one database file, `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`. It can get very large: one person [reported 97 GB](https://forum.cursor.com/t/state-vscdb-grew-from-3-1-gb-97-gb-macos/166013) in July 2026. A member of Cursor's staff answered that the editor does not clean up this history by itself.

Do not delete the file. Cursor's staff [describe a way to shrink it](https://forum.cursor.com/t/macos-globalstorage-61-1gb/171211):

1. Open the Command Palette with Cmd+Shift+P.
2. Run "GC Agent KV Blobs". It clears leftover data and keeps your chats. It needs about as much free space as the file takes now.
3. Quit Cursor with Cmd+Q.

In that thread, a 52 GB file went down to 32 GB. To go further, "Developer: Delete Old Chats" removes chats older than an age you pick, for good. Export any you want to keep first.

Cursor's agent keeps its own transcripts in `~/.cursor`, under `chats` and `projects`. Ours was 2.0 GB in December 2026: 689 MB of extensions, 680 MB of snapshots, 660 MB of projects and 38 MB of chats. The editor is not installed on that Mac, so this leaves its database out.

## What are worktrees, and are they safe to delete?

A worktree is a second working copy of a project, made so two agents do not edit the same files. It is safe to delete once its work is committed and pushed, and you have copied out ignored files such as `.env`. Before that, it may hold the only copy.

They are large because each one can install its own packages and make its own build. On our Mac, one agent app's worktrees took 8.3 GB across four projects. One developer [reported 112 GB of agent leftovers](https://x.com/preetsuthar17/status/2116803898111656038) in November 2026, in a post about their own cleanup tool.

Each tool has its own rule for old ones:

| Tool | Where | What it removes by itself |
| --- | --- | --- |
| Claude Code | `.claude/worktrees` inside your project | Subagent and background ones after 30 days, if they hold no changed files or unpushed commits |
| Codex | `~/.codex/worktrees` | Those of archived chats, and all but the 15 most recent. Pinned and running chats keep theirs. It saves a snapshot first and can restore it |
| Cursor | Set by the app | All but the 25 newest, **even with uncommitted work** |

The Cursor row deserves care. [Its documentation](https://docs.grok.com/build/agents-window/configuration/worktrees), which now calls the editor Grok Build, says cleanup "does not read git status". Commit or push what you want to keep, or raise `cursor.worktreeMaxCount`.

To see a project's worktrees, run `git worktree list` inside it. To remove one, use `git worktree remove` and its path. Git refuses if the worktree has changed or untracked files, so leave out `--force`. Neither Git nor Claude Code warns you about ignored files.

## Where do Ollama, LM Studio and Hugging Face keep models?

Each has its own folder, and none of them shares with the others. The same model in two tools takes the space twice.

| Tool | Folder | On our Mac | How to remove one |
| --- | --- | --- | --- |
| [Ollama](/en/folders/ollama-models/) | `~/.ollama/models` | 46 GB, three models | `ollama rm` and the model's name |
| [LM Studio](/en/folders/lm-studio-models/) | `~/.lmstudio/models` | Empty, plus 2.0 GB of extensions | My Models, in the app |
| [Hugging Face](/en/folders/huggingface-cache/) | `~/.cache/huggingface` | Not measured | `hf cache rm` |

If you need space today, start here. On our Mac, three models took more room than everything else we measured here, and you can download them again.

## What does LightMac do with these files?

We make LightMac, so here is exactly what it does. One-click Clean never takes a chat or a model.

- **Chats:** listed only after you choose an age, and never one newer than 30 days. Claude's `memory/` folders are left out. For Cursor it lists the agent transcripts, not the editor's database.
- **Models:** listed with their sizes, for you to decide.
- **Worktrees:** never removed. In `~/.codex/worktrees`, `~/.claude/worktrees` and `~/.t3/worktrees` it can clean the build output inside, once nobody has worked there for six hours and no app has it open. It skips the two newest copies of each project. It does not look in a project's own `.claude/worktrees` yet.

For the rest of a developer's disk, read [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

We measured one Mac with `du -sh` in December 2026. Your sizes will differ. We read the documentation on 23 December 2026.

- Anthropic, [Explore the .claude directory](https://code.claude.com/docs/en/claude-directory): what is stored, the 30-day cleanup and `claude purge`.
- Anthropic, [Worktrees](https://code.claude.com/docs/en/worktrees): where Claude Code makes them and when it removes them.
- OpenAI, [Advanced configuration](https://learn.chatgpt.com/docs/config-file/config-advanced) and [Worktrees](https://learn.chatgpt.com/docs/environments/git-worktrees): history, the limit of 15 and snapshots.
- Cursor, [Worktrees](https://docs.grok.com/build/agents-window/configuration/worktrees): the limit of 25 and what cleanup does not check.
- Cursor staff, on the [Cursor forum](https://forum.cursor.com/t/state-vscdb-grew-from-3-1-gb-97-gb-macos/166013), July 2026, and [again](https://forum.cursor.com/t/macos-globalstorage-61-1gb/171211) in September 2026: the chat database and how to shrink it.
- Ollama, [FAQ](https://docs.ollama.com/faq): where models are stored.
- Hugging Face, [Environment variables](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) and [the `hf` command](https://huggingface.co/docs/huggingface_hub/guides/cli).
- Lydia Hallie, [post on X](https://x.com/lydiahallie/status/2118045439803195567), 4 November 2026.
- Preet Suthar, [post on X](https://x.com/preetsuthar17/status/2116803898111656038), 1 November 2026.
