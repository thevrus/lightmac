---
title: "Can I delete node_modules in old projects? Lockfile check first"
description: Yes, if the project has a lockfile. npm ci or your package manager installs the same tree again. Without a lockfile, nothing can restore it exactly.
date: 2026-12-18
path: <project>/node_modules
safe: Yes when a lockfile sits next to it. Without a lockfile the same versions cannot be restored, so leave it.
comesBack: At the next install, from the lockfile. It needs the network unless the package manager's cache has the packages.
lightmac: Listed on its own screen. One-click Clean takes it only when no file in the project changed for 90 days, nothing has the project open, and a lockfile can recreate it.
---

Yes, you can delete `node_modules` in a project you have not touched for a while, as long as a lockfile sits next to it. The folder holds the installed dependencies of one project. The lockfile records exactly which versions those were. With both `package.json` and the lockfile, an install rebuilds the same tree. Without the lockfile, it cannot.

## Is it safe to delete node_modules?

It is safe when the project has `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` or `yarn.lock`. Your source is not in `node_modules`. Check three things first:

1. The lockfile exists and is in the project folder, not only in a parent folder.
2. You did not edit files inside `node_modules`. A patch made there by hand is lost.
3. The lockfile has no uncommitted changes. If it does, the next install may not match the tree you are deleting.

## How do I get node_modules back?

With npm, run `npm ci`. Its [documentation](https://docs.npmjs.com/cli/v11/commands/npm-ci) says it needs an existing `package-lock.json` or `npm-shrinkwrap.json`, removes a `node_modules` that is already there, and exits with an error if the lockfile and `package.json` disagree, instead of rewriting the lockfile. pnpm and Yarn read their own lockfiles and install from them in the same way.

Packages come from the manager's download cache when they are in it, and from the network when they are not. If you cleared that cache too, the first install is a full download. Both folders are on [the npm, pnpm and Yarn caches page](/en/folders/npm-pnpm-yarn-caches/).

## How do I find node_modules folders on my Mac?

This command only reads. It lists every `node_modules` folder under a directory without going inside them:

```
find ~/Developer -name node_modules -type d -prune
```

Replace `~/Developer` with where your projects live. To see sizes, pipe the list into `du`:

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Scanning your whole home folder this way is slow. Start with the folder you keep code in.

## Why do many node_modules folders add up to less than their sizes?

With pnpm, files in `node_modules` are hard links to one copy in the store. pnpm's [documentation](https://pnpm.io/symlinked-node-modules-structure) says every file of every package inside `node_modules` is a hard link to the content-addressable store, and the symbolic links only build the dependency graph. Two projects with the same package share the disk blocks. So deleting one pnpm project's `node_modules` frees little, and the numbers in a listing can add up to more than you get back.

npm and Yarn classic copy files, so each project's folder takes its own space. That is why old npm projects are the large ones.

| Case | Delete it? | What comes back |
| --- | --- | --- |
| Lockfile, no local edits | Yes | The same versions, at the next install |
| No lockfile | Leave it | A new install may pick newer versions |
| Lockfile with uncommitted changes | Look first | Whatever the edited lockfile says |
| pnpm project | Frees little | Links to the store, back in seconds |

## What LightMac does with node_modules

LightMac lists dependency folders on their own screen, with their own button. One-click Clean takes a project's folders only when all of these hold: no file in the project changed for 90 days, nothing has the project open (an editor, a terminal, a running `node`), a lockfile can recreate them, and nothing of yours is inside. A project with no lockfile is never offered, and one whose lockfile has uncommitted changes is left for you. Removing dependencies never touches your source. What LightMac removes goes to the Trash, and Undo puts it back. See [What LightMac cleans](/en/safety/).

The package managers' own caches are separate, and cleared separately: [npm, pnpm and Yarn caches](/en/folders/npm-pnpm-yarn-caches/). Another cache that fills while you work is [Homebrew's](/en/folders/homebrew-cache/). The wait for each is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Requires a lockfile, removes existing `node_modules`, errors on a mismatch.
- pnpm, [Symlinked node_modules structure](https://pnpm.io/symlinked-node-modules-structure). Files are hard links into the store.
