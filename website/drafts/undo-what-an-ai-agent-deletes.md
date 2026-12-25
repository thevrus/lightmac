---
# DRAFT, 2026-12-22. Not built: it sits outside src/content. `clm trash` and `clm guard` are on feat/agent-undo, not released.
# To publish, once they ship and the owner agrees: move this file to src/content/articles/, set `date`, add the drawing
# (the .drawing.ts file beside this one) to src/drawings/articles.ts, and run the commands below again on the released app.
title: Can you undo what an AI agent deletes on a Mac?
description: Not if it used rm. How to make Claude Code, Codex or Cursor use the Trash instead, what one command puts back, and which deletes still get through.
date: 2026-12-22
---

Not if it used `rm`, as most agents do. `rm` skips the Trash, so what is left is git, a backup, or nothing. What you can do is stop the agent before it runs `rm`, and have it move the files to the Trash instead. LightMac's command line, `clm`, does both parts, and one command puts the files back.

It has happened. In December 2025 Claude Code [deleted most of someone's Mac](https://simonwillison.net/2025/Dec/9/claude/) while removing three folders. The command ended in one path too many:

```
rm -rf tests/ patches/ plan/ ~/
```

`~/` is the whole home folder. Two months earlier, a Claude Code user on Linux under Windows [reported the same kind of loss](https://github.com/anthropics/claude-code/issues/10077): they saw the command running and stopped it, and their files were already gone.

## Can Claude Code rewind a deleted file?

Only a file it had already edited with its own editing tools in that conversation. Anthropic's page on checkpoints says a file that only shell commands changed [isn't tracked and stays as it is](https://code.claude.com/docs/en/checkpointing). It sends you to git for the rest.

Git has the files you committed. It does not have your `.env`, the notes you never added, or this morning's work.

## How do I make an agent use the Trash instead of rm?

Give it a command that takes the same words. `clm trash` accepts the `-r` and `-f` that agents type by habit, so only the first word changes:

```
rm -rf dist
clm trash -rf dist
```

The folder goes to the Trash whole. The answer holds an id and the exact command to take it back:

```
clm undo <id>
```

Undo never writes over anything. If a new `dist` has been built since, the old one stays in the Trash.

Nothing is freed until you empty the Trash. After that there is nothing to undo.

## How do I stop Claude Code, Codex or Cursor from running rm?

With a hook: a program the agent asks before each shell command. This prints the lines to add, and the file they go in. It changes nothing itself.

```
clm guard --agent claude --setup
```

For Claude Code, that is `~/.claude/settings.json`. Add the lines to what is already there; do not replace the file.

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "/Applications/LightMac.app/Contents/MacOS/clm guard --agent claude"
          }
        ]
      }
    ]
  }
}
```

Use `--agent codex` or `--agent cursor` for the other two. Codex skips a new hook until you approve it, so run `/hooks` there once.

From then on, an agent that tries `rm -rf dist` in your project is stopped and told: "Stopped by LightMac: this would delete files for good. Run it again with `clm trash` in place of `rm`, with the same paths (-r and -f are accepted) and without sudo." It is also told how to undo, and to leave alone anything `clm trash` refuses. So it can carry on without you.

## Which deletes does it stop, and which get through?

It stops the usual ones and misses the rest. We gave it 15 commands on 22 December 2026, as Claude Code would send them from a project folder:

| Command | What happens |
| --- | --- |
| `rm -rf dist` | Stopped |
| `sudo rm -rf dist` | Stopped |
| `bash -c "rm -rf dist"` | Stopped |
| `rm -rf $DIR` | Stopped |
| `find . -name "*.log" -delete` | Stopped |
| `git clean -fd` | Stopped |
| `git clean -nd` | Runs: it only lists |
| `rm -rf /tmp/build` | Runs: a temporary folder |
| `git reset --hard` | Runs |
| `git checkout -- .` | Runs |
| `python3 -c '…shutil.rmtree("dist")'` | Runs |
| `make clean`, `npm run clean` | Runs, whatever the script deletes |
| `mv a b`, `echo x > notes.txt` | Runs, even over a file you have |

Those last five rows can all lose work. The hook reads the text of a command, not what a program does once it starts. If it cannot read a command, it lets it run. Think of a seat belt: wear it, and still commit often and keep a backup.

## What will clm trash refuse to move?

Among others: Documents, Desktop, Pictures, your keys in `~/.ssh`, anything outside your home folder, a symbolic link, and a file a program has open. Anything right at the top of your home folder stays too, file or folder. Each one comes back with its reason, and the agent is told to leave it there and tell you.

Try that December command with `clm trash` in place of `rm`. The three folders go to the Trash, and `~/` is refused.

## The agent already ran rm. What now?

Stop the agent first, so nothing writes over the disk. Then look in this order:

1. Git. `git status` lists the tracked files that are gone, and `git restore <path>` brings back the committed version.
2. Your editor. A file that is still open in a window can be saved again.
3. Time Machine, or whatever else backs up your Mac.

LightMac cannot help here. It can only put back what it moved.

## Sources

- Simon Willison, [A quote from Claude](https://simonwillison.net/2025/Dec/9/claude/), 9 December 2025. The command, as Claude read it from the user's log.
- Claude Code, [issue 10077](https://github.com/anthropics/claude-code/issues/10077), 21 October 2025. One person's report, on Ubuntu under Windows.
- Anthropic, [Checkpointing](https://code.claude.com/docs/en/checkpointing) and [Hooks](https://code.claude.com/docs/en/hooks), read 22 December 2026.
- OpenAI, [Codex hooks](https://learn.chatgpt.com/docs/hooks), read 22 December 2026. New hooks need your approval.
