---
title: "Can I delete the npm, pnpm and Yarn cache? Paths and commands"
description: Yes. The npm, pnpm and Yarn caches only hold downloads, so the next install fetches them again. Here are the paths, the commands and why _npx is different.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Yes for the download caches. The next install fetches again. ~/.npm/_npx is different, because npx runs tools from it.
comesBack: A download at the next install, so you need the network once for each package you use.
lightmac: The app's Clean takes the npm, pnpm and Yarn download caches, recently used ones too. npx tools and the Yarn Berry global cache wait for you.
measured: 65 MB in ~/.npm/_cacache, and 13 GB in the pnpm store (v3 5.3 GB, v10 148 MB, v11 7.7 GB), on one of our Macs in December 2026
---

Yes, you can delete the npm, pnpm and Yarn caches. They hold packages the manager downloaded, so the worst outcome is a download at your next install. Your projects, their `node_modules` folders and their lockfiles are not in them. The one folder in the same area that is not a plain cache is `~/.npm/_npx`, covered below.

## Where does each package manager keep its cache?

| Manager | Default path on macOS | Ask the tool |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

npm's [documentation](https://docs.npmjs.com/cli/v11/commands/npm-cache) puts the cache at `~/.npm` on POSIX systems, with the data in a folder named `_cacache`. pnpm's [store setting](https://pnpm.io/settings/store) defaults to `~/Library/pnpm/store` on macOS, unless `$PNPM_HOME` or `$XDG_DATA_HOME` is set. If your path differs, those variables or a `storeDir` setting are the reason. Ask the tool, as in the table, instead of assuming.

## How do I clear the npm cache?

Run `npm cache clean --force`. npm's docs call clearing "typically unnecessary", because the cache is self-healing and corrupted data is deleted and fetched again. The `--force` flag is required because the cache should only be cleared to reclaim disk space.

To check it instead, run `npm cache verify`. It works offline, removes data that is no longer needed and checks the integrity of what is left. On one of our Macs `~/.npm/_cacache` held 65 MB, so for many people this is the small one.

## How do I clear the pnpm store?

Run `pnpm store prune`. It removes packages that no project on the system uses. pnpm's [store documentation](https://pnpm.io/cli/store) says pruning has no side effects on your projects, and a package it removed is downloaded again when needed. It also says pnpm keeps old versions after an update, so unused packages build up until you prune.

pnpm saves disk by [hard-linking](https://pnpm.io/symlinked-node-modules-structure) every file in `node_modules` to one copy in the store. That has two consequences. A project's `node_modules` takes little extra space on its own. And a package that any project still links is not unused, so prune leaves it.

On one of our Macs the store was 13 GB, in three folders named for the store version: v3 at 5.3 GB, v10 at 148 MB and v11 at 7.7 GB. `pnpm store path` prints the one your pnpm uses now. We found no pnpm documentation that explains the older version folders, so treat the other two as leftovers to check, not as proven safe by prune. They are download data like the rest, but the way to be sure is `pnpm store path`, then a look at what else sits beside it.

## How do I clear the Yarn cache?

In Yarn classic, `yarn cache clean` [clears the global cache](https://classic.yarnpkg.com/en/docs/cli/cache), and the next `yarn install` fills it again. `yarn cache dir` prints where it is and `yarn cache list` lists the packages in it. You can also give module names to clean only those.

In Yarn Berry the command behaves differently. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) removes the per-project cache by default, `--mirror` removes the global mirror instead, and `--all` removes both. With the default `enableGlobalCache: true`, Yarn stores [cache files in its global folder](https://yarnpkg.com/configuration/yarnrc) instead of the project, and `globalFolder` sets where that is. Run `yarn install` after you clean it.

## Why is ~/.npm/_npx different?

It is not a download cache in the same sense. `npx` installs a tool there and runs it from that folder. MCP servers that start with `npx` are one example. If you delete the folder while one is running, that tool loses its modules. npm has its own commands for it: `npm cache npx ls` lists the entries, `npm cache npx rm` removes some or all, and `npm cache npx info` shows one. Quit the tools that use it first.

## What LightMac does with these caches

The npm cache (`~/.npm/_cacache` and `_prebuilds`), the pnpm store and its metadata cache, pnpm `dlx` installs and the Yarn classic cache are download caches that the app's Clean takes, recently used ones included. The `clm` command waits until they have been unused for 3 days.

Related: the project folders these caches feed are on the [node_modules page](/en/folders/node-modules/), and the other package caches are on [Homebrew's cache](/en/folders/homebrew-cache/) and [Gradle, Cargo and Maven](/en/folders/gradle-cargo-maven-caches/). The wait for each is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- npm, [npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache). Location, `clean --force`, `verify`, `npx` subcommands, self-healing.
- pnpm, [pnpm store](https://pnpm.io/cli/store) and [store settings](https://pnpm.io/settings/store). `store path`, `store prune`, default `storeDir`.
- pnpm, [Symlinked node_modules structure](https://pnpm.io/symlinked-node-modules-structure). Hard links to the store.
- Yarn classic, [yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) and [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Checked locally: `npm cache --help`, `du -sh`.
