---
title: "可以删除 npm、pnpm 和 Yarn 缓存吗？路径和命令"
description: 可以。npm、pnpm 和 Yarn 缓存只保存下载内容，所以下次安装会重新拉取。这里给出路径、正确命令，以及为什么 _npx 不同。
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: 下载缓存可以。下次安装会重新拉取。~/.npm/_npx 不同，因为 npx 从那里运行工具。
comesBack: 下次安装时一次下载，所以每个你用过的包都需要联网一次。
lightmac: 应用的清理会处理 npm、pnpm 和 Yarn 下载缓存，近期用过的也包括在内。npx 工具和 Yarn Berry 全局缓存等你来决定。
measured: 在我们一台 Mac 上（2026 年 12 月），~/.npm/_cacache 为 65 MB，pnpm 存储为 13 GB（v3 5.3 GB、v10 148 MB、v11 7.7 GB）
---

可以删除 npm、pnpm 和 Yarn 缓存。它们保存管理器下载的包，所以最坏结果是下次安装时下载一次。你的项目、它们的 `node_modules` 文件夹和锁文件不在其中。同一区域里唯一不是普通缓存的文件夹是 `~/.npm/_npx`，下面会讲。

## 每个包管理器把缓存放在哪里？

| 管理器 | macOS 默认路径 | 询问工具 |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

npm 的[文档](https://docs.npmjs.com/cli/v11/commands/npm-cache)将缓存放在类 POSIX 系统上的 `~/.npm`，数据在名为 `_cacache` 的文件夹里。pnpm 的[存储设置](https://pnpm.io/settings/store)默认在 macOS 上为 `~/Library/pnpm/store`，除非设置了 `$PNPM_HOME` 或 `$XDG_DATA_HOME`。如果你的路径不同，那些变量或 `storeDir` 设置就是原因。不要想当然，按表格那样询问工具。

## 如何清空 npm 缓存？

运行 `npm cache clean --force`。npm 文档称清空缓存“通常没有必要”，因为缓存具有自愈能力，损坏的数据会被删除并重新拉取。`--force` 标志是必需的，因为本应只在需要回收磁盘空间时清空缓存。

改为检查它，运行 `npm cache verify`。它在离线也能工作，会移除不再需要的数据，并检查剩余内容完整性。在我们一台 Mac 上，`~/.npm/_cacache` 为 65 MB，所以对许多人来说这是小的一项。

## 如何清理 pnpm 存储？

运行 `pnpm store prune`。它移除系统上没有任何项目使用的包。pnpm 的[存储文档](https://pnpm.io/cli/store)表示，清理对你的项目没有副作用，被它移除的包在需要时会重新下载。它还表示 pnpm 在更新后保留旧版本，所以未用包会积攒，直到你清理为止。

pnpm 通过把 `node_modules` 中每个文件[硬链接](https://pnpm.io/symlinked-node-modules-structure)到存储中一份副本来节省磁盘。这带来两个后果。一个项目自己的 `node_modules` 几乎不占额外空间。而任何项目仍链接的包便不是未用的，所以清理会保留它。

在我们一台 Mac 上，存储为 13 GB，分布在以存储版本命名的三个文件夹中：v3 5.3 GB、v10 148 MB、v11 7.7 GB。`pnpm store path` 打印你当前 pnpm 使用的那个。我们没有找到解释旧版本文件夹的 pnpm 文档，所以把其他两个当作需要检查的残留，不要当作已被 prune 证明安全。它们和其余部分一样是下载数据，但确保的方法是 `pnpm store path`，然后看旁边还有什么。

## 如何清空 Yarn 缓存？

在 Yarn classic 中，`yarn cache clean` [清空全局缓存](https://classic.yarnpkg.com/en/docs/cli/cache)，下一次 `yarn install` 会把它重新填满。`yarn cache dir` 打印它在哪里，`yarn cache list` 列出其中的包。你也可以给出模块名，只清理那些。

在 Yarn Berry 中命令行为不同。[yarn cache clean](https://yarnpkg.com/cli/cache/clean) 默认移除按项目缓存，`--mirror` 改为移除全局镜像，`--all` 两者都移除。默认 `enableGlobalCache: true` 时，Yarn 把[缓存文件存放在全局文件夹](https://yarnpkg.com/configuration/yarnrc)而不是项目里，`globalFolder` 设定该位置。清理后运行 `yarn install`。

## 为什么 ~/.npm/_npx 不同？

它不是同一种意义上的下载缓存。`npx` 会把工具安装到那里，并从那个文件夹运行它。用 `npx` 启动的 MCP 服务器就是一例。如果在某个工具运行时删除该文件夹，那个工具会失去它的模块。npm 有自己的命令：`npm cache npx ls` 列出条目，`npm cache npx rm` 移除部分或全部，`npm cache npx info` 显示一个。先退出使用它的工具。

## LightMac 对这些缓存的处理

npm 缓存（`~/.npm/_cacache` 和 `_prebuilds`）、pnpm 存储及其元数据缓存、pnpm `dlx` 安装和 Yarn classic 缓存都是下载缓存，应用的清理会处理它们，近期用过的也包括在内。`clm` 命令要等它们闲置 3 天。`~/.npm/_npx` 和 Yarn Berry 全局缓存（`~/.yarn/berry/cache`）标记为需复核，等你来决定。LightMac 移除的一切进入废纸篓，撤销可以放回去。清单见[LightMac 清理的内容](/zh-cn/safety/)。

相关：这些缓存喂给的项目文件夹在 [node_modules 页](/zh-cn/folders/node-modules/)上，其他包缓存在 [Homebrew 的缓存](/zh-cn/folders/homebrew-cache/)和[Gradle、Cargo 和 Maven](/zh-cn/folders/gradle-cargo-maven-caches/)上。每一种的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- npm，[npm 缓存](https://docs.npmjs.com/cli/v11/commands/npm-cache)。位置、`clean --force`、`verify`、`npx` 子命令、自愈。
- pnpm，[pnpm 存储](https://pnpm.io/cli/store)和[存储设置](https://pnpm.io/settings/store)。`store path`、`store prune`、默认 `storeDir`。
- pnpm，[符号链接的 node_modules 结构](https://pnpm.io/symlinked-node-modules-structure)。到存储的硬链接。
- Yarn classic，[yarn 缓存](https://classic.yarnpkg.com/en/docs/cli/cache)。`dir`、`list`、`clean`。
- Yarn，[yarn cache clean](https://yarnpkg.com/cli/cache/clean)和[.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc)。`--mirror`、`--all`、`enableGlobalCache`、`globalFolder`。
- 本地核查：`npm cache --help`、`du -sh`。
