---
name: read-the-damn-docs
description: >-
  Use when implementing, upgrading, debugging, or answering anything that
  depends on a third-party library, framework, SDK, CLI, API, or cloud service;
  when asked for latest, current, or official behavior; on errors that look like
  API drift; or for auth, billing, data, migration, or compliance code. Read the
  primary docs for the version in use before relying on memory.
---

# Read The Damn Docs

If an answer about behavior outside your own code would be wrong when your
memory is stale, read the primary source first. How costly a mistake would be
decides how deep you read.

## When

- The task adds, upgrades, configures, or calls a third-party package, SDK,
  CLI, API, or service, or an error mentions deprecation, unknown options,
  missing exports, or a version mismatch.
- The user asks about the present state of anything outside the repo, in any
  wording.
- A wrong answer is costly or hard to reverse: security, auth, money, user data,
  migrations, or persisted or public contracts (wire formats, schemas, IDs).
  Read deeper here.
- The repo has its own docs, ADRs, schemas, or specs that could define the
  contract.
- You are about to write "usually", "probably", or "from memory". Being sure
  from memory is not a reason to skip the check.
- You are putting a claim about external behavior into a durable instruction
  (CLAUDE.md, a rule, a skill, a code comment, a PR body). Agents will follow it
  on every turn. Claims copied from upstream skills or READMEs need checking too.

Skip it for typo fixes, formatting, plain language syntax, and self-contained
code with no external contract. Also skip it when a nearby call site or this
session's earlier reading already answers the question.

## Source order

Start with the cheapest source that can answer authoritatively:

1. The repo: its docs, specs, generated types, tests, and the lockfile (for the
   installed version).
2. The installed dependency's own types, source, or `--help`.
3. The environment's docs tool, if it has one (for example context7:
   `resolve-library-id`, then `query-docs`).
4. Official docs, API references, migration guides, and changelogs on the web.
   Fetch the URL directly when you know it; search only when you don't.

Before adding a new dependency, check the registry for its current version
using that ecosystem's tool, then read the docs for that major version. Use
community posts only to debug symptoms, once the official contract is known.

## Workflow

1. Name the exact surface, and the installed and target versions.
2. Run the independent lookups (lockfile, local types, docs query) in parallel.
   Pull out only the facts the task needs: names, defaults, limits,
   permissions, and breaking changes.
3. Implement with those facts. If the docs and the repo's code disagree, say so.
4. Run the smallest useful check: typecheck, test, build, or dry run. When the
   docs changed the result, name them in the answer.

If the docs can't be reached (no network, no auth, missing files), say so before
relying on memory. Narrow the uncertainty with source or types, and don't
present the result as confirmed-current.

## This repo

The local contract comes first.

- Product scope: `docs/v1.md`. Sources and licenses: `docs/research.md`.
- Dependency versions: `Package.resolved`. Read the pinned revision, not a newer major.
- Apple frameworks: the SDK headers installed with the toolchain, then Apple's documentation for the OS this Mac is running.
- Homebrew: `brew --help` and the JSON API. Do not run `brew install`, `uninstall`, or `upgrade` unless the user asks. No network calls except Homebrew's API.
- Do not copy from a project whose license does not fit GPL-3.0; check the license before you open the code. Code or rules taken from another project keep their notice in `NOTICE`.
