---
title: "Mac developer files: what you can delete, what comes back"
description: DerivedData, simulators, node_modules, and Docker images mostly come back after you delete them. Archives and volumes do not. How long you wait for each.
date: 2026-12-10
updated: 2026-12-22
---

Most of the big developer folders on a Mac come back. DerivedData rebuilds on the next compile. A `node_modules` tree comes back from a lockfile. An Xcode archive does not come back. Neither does a Docker volume, or a project with no lockfile.

## Can I delete Xcode DerivedData?

Yes. `~/Library/Developer/Xcode/DerivedData` is build output: compiled products, the index, logs, and package checkouts. Your source, your git history, and your archives are not in it.

Xcode 27 added a Delete Derived Data menu item. In the [WWDC26 Xcode lab](https://developer.apple.com/videos/play/wwdc2026/8013/), a viewer thanked the team for it, after years of deleting the folder by hand. The Xcode team's answer is worth keeping: running out of disk is a real reason to do it, and so is a build that is stuck. They also said they do not think you should have to. Deleting it is often a workaround for a bug, yours or theirs, and if the same failure comes back you should send them a report instead of making a habit of it.

Use that menu for the project you have open. If you clear the folder in Finder instead, quit Xcode first. The next build of each project is a full build, and indexing starts over. That is the whole cost.

If the project itself is gone, there is nothing to rebuild. LightMac treats that DerivedData folder as junk for that reason. A folder whose project is still on disk is the case with the wait.

## Can I delete iOS DeviceSupport and Xcode Archives?

DeviceSupport, yes. Archives, no. `~/Library/Developer/Xcode/iOS DeviceSupport` (and the watchOS folder beside it) holds debug symbols for devices you have plugged in. Plug the same device in again and Xcode copies them again. That is a wait, not a lost file.

Archives are the other folder in the same area, and they are not a cache. An archive is a build you exported or uploaded. LightMac's note on that row is "Builds you shipped; keep the ones you may need to debug." Throw one away only when you are sure you will never need that build's symbols again. Nothing recreates it.

## Can I delete iOS simulators?

Only the ones that can no longer boot, unless you know what is on the others. A simulator device, under `~/Library/Developer/CoreSimulator/Devices`, contains the apps and data you put on it. That is closer to a phone than to a cache. LightMac leaves a simulator that can still boot for you to choose. One that simctl reports as unavailable, whose runtime is not installed, can never boot. That one is safe to treat as cold.

The runtimes themselves are large. Remove one you no longer boot from Xcode, or with `simctl`, one runtime at a time. Do not drag the CoreSimulator folder to the Trash. Listing what is installed only reads:

```
xcrun simctl runtime list
```

## Can I delete node_modules?

Yes, if the project has a lockfile. A `node_modules` folder is the installed dependencies of one project. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) requires a `package-lock.json` (or `npm-shrinkwrap.json`), removes the existing `node_modules` contents, and installs exactly what the lockfile says. It will not write a new lockfile. Yarn, pnpm, and Bun have their own lockfiles and do the same job. The wait is the install, and it needs the network the first time the packages are not already cached.

No lockfile next to the project means nothing can put that tree back the way it was. LightMac does not offer that folder. A project whose lockfile has uncommitted changes is also left for you. The dependency list is its own screen, with its own button. One-click Clean takes a project's folders only when no file in the project changed for 90 days and nothing has it open. The details are on [Can I delete node_modules in old projects?](/en/folders/node-modules/).

The package manager's download cache is a different folder: npm's cache, Yarn's, pnpm's store. The next install fills it again. Deleting the cache does not delete the project's `node_modules`, and deleting `node_modules` does not empty the cache. Ten copies of one tree can also share disk blocks, so a headline that adds their sizes is not the space you get back.

## How do I free Docker space without losing data?

Images and build cache come back the next time you pull or build. Volumes do not. They hold databases and other data you created inside Docker. `docker system df` shows what is reclaimable. `docker system prune` removes stopped containers, unused networks, dangling images, and build cache, and it asks first. Leave volumes out of that command.

The disk image file, `Docker.raw`, is not one of these. Finder can show its maximum size rather than the bytes it uses, and deleting it throws away every image and container. That distinction is in [Why Mac storage is still full after you delete files](/en/articles/why-mac-storage-numbers-disagree/). Quitting Docker when you are finished is the speed question, in [Why is my Mac slow?](/en/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Where does Ollama store models, and can I delete them?

[Ollama stores models in `~/.ollama/models`](https://docs.ollama.com/faq) on a Mac, unless `OLLAMA_MODELS` points somewhere else. `ollama ls` lists them. `ollama rm` removes a model. Use it instead of deleting files in the folder by hand. The models come back with `ollama pull`. They are large, and they are not logs. LightMac does not put them in the one-click clean.

Hugging Face keeps the hub cache in `~/.cache/huggingface/hub` by default. The folder above it, `~/.cache/huggingface`, is `HF_HOME`, and [Hugging Face says that folder holds your token and the cache.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) The token file is `~/.cache/huggingface/token`. Delete a model from the hub cache, or with `hf cache rm`. Leave the token file where it is.

## How long does each developer folder take to come back?

| Folder | Comes back? | The wait |
| --- | --- | --- |
| DerivedData, project still on disk | Yes, next build | A full build and a new index |
| DerivedData, project gone | Nothing to rebuild | None |
| Device support symbols | Yes, next time you plug that device in | The copy Xcode makes |
| Archives | No | Keep any build you may still have to debug |
| Simulator that can still boot | The data on it is yours | Your decision |
| Simulator whose runtime is gone | Only if you reinstall that runtime | A multi-gigabyte download |
| `node_modules` with a lockfile | Yes | `npm ci`, or the equivalent for Yarn, pnpm, or Bun |
| `node_modules` with no lockfile | No | Leave it |
| npm, Yarn, or pnpm cache | Yes, next install | A download |
| Docker images and build cache | Yes, next pull or build | The download or the build |
| Docker volumes | No | Leave them |
| Ollama or Hugging Face models | Yes, a download | Often a long one. The Hugging Face token stays |

Each folder has its own page, with the exact path, the commands and what LightMac does with it, under [Folders](/en/folders/).

If a row says the folder does not come back, it does not belong in a one-click clean. The files a cleaner must refuse even when they sit next to a cache are in [What a Mac cleaner must never delete](/en/articles/what-a-mac-cleaner-must-never-delete/).

## Sources

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26 session 8013. The Delete Derived Data menu, and why the Xcode team would rather you did not need it.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Requires a lockfile, removes existing `node_modules` contents, does not rewrite the lockfile.
- Ollama, [FAQ: where models are stored](https://docs.ollama.com/faq). On macOS, `~/.ollama/models`.
- Hugging Face, [Environment variables](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` holds the token and the cache. Default `~/.cache/huggingface`.
- Docker Docs, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). What `docker system prune` removes, and what deleting the disk image destroys.
