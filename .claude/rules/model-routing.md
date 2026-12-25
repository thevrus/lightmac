# Model routing (always on)

Full rules: `.claude/skills/efficient-claude/SKILL.md` (load when routing feels unclear).
A hook blocks any Agent call without `model` unless the agent pins one.

| Tier | Agent / `model` | Effort | Use for |
| --- | --- | --- | --- |
| Scan | `scan` / haiku | low | grep, inventory, log reduction, one-file summary |
| Build | `build` / sonnet | medium | bounded edits from a clear spec, tests from a pattern, UX copy |
| Reason | `reason` / opus | medium | ambiguous scope, multi-file refactor, root cause, review + edits |
| Frontier | fable | medium | output is the deliverable, no pattern, unsupervised, security/money, "do it right" |
| Gate | `frontier-review` / fable | medium | read-only SHIP / FIX-FIRST / RETHINK before anything ships |

- Tier = highest of complexity, blast radius, reversibility, ambiguity. Deletion, Trash/journal, tier rules, Analytics: never below Reason.
- Work inline when the brief costs more than the task. Delegate only to change tier or isolate context. One level deep.
- Escalate one dial at a time on evidence: missing verifier → add check; lazy → effort up; wrong with context → model up. Opus at high misses twice → Fable.
- Say the route in one line when delegating. Judge is never the generator.
