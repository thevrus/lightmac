---
title: "旧项目中的 node_modules 可以删除吗？先检查锁文件"
description: 可以，前提是项目有锁文件。npm ci 或你的包管理器会重新安装同一棵树。没有锁文件时，无法精确恢复它。
date: 2026-12-18
path: <project>/node_modules
safe: 旁边有锁文件时可以。没有锁文件时，相同版本无法恢复，所以保留它。
comesBack: 下次安装时，从锁文件恢复。除非包管理器缓存里有这些包，否则需要网络。
lightmac: 单独一个界面列出。一键清理只在项目中没有任何文件变更满 90 天、没有东西打开项目、且锁文件能重新生成它时才处理。
---

可以删除一个你有段时间没动过、旁边有锁文件的项目的 `node_modules`。该文件夹保存一个项目的已安装依赖。锁文件确切记录了那些版本分别是什么。有了 `package.json` 和锁文件，一次安装就能重建同一棵树。没有锁文件，就不行。

## 删除 node_modules 安全吗？

当项目有 `package-lock.json`、`npm-shrinkwrap.json`、`pnpm-lock.yaml` 或 `yarn.lock` 时是安全的。你的源代码不在 `node_modules` 里。先检查三件事：

1. 锁文件存在并且在项目文件夹里，不仅仅在上层文件夹里。
2. 你没有编辑过 `node_modules` 里面的文件。手动在那里打的补丁会丢失。
3. 锁文件没有未提交更改。如果有，下一次安装可能与你删除的树不一致。

## 如何把 node_modules 弄回来？

用 npm时，运行 `npm ci`。它的[文档](https://docs.npmjs.com/cli/v11/commands/npm-ci)表示，它需要已有的 `package-lock.json` 或 `npm-shrinkwrap.json`，会移除已存在的 `node_modules`，并且如果锁文件与 `package.json` 不一致就报错退出，而不是重写锁文件。pnpm 和 Yarn 读取各自的锁文件，并以相同方式从中安装。

包在管理器下载缓存里时从那里来，不在时从网络来。如果你也清空了那个缓存，第一次安装将是一次完整下载。两个文件夹都在 [npm、pnpm 和 Yarn 缓存页](/zh-cn/folders/npm-pnpm-yarn-caches/)上。

## 如何在 Mac 上找到 node_modules 文件夹？

这条命令只会读取。它列出某个目录下每个 `node_modules` 文件夹，不会进入它们：

```
find ~/Developer -name node_modules -type d -prune
```

把 `~/Developer` 替换为你的项目所在位置。要看大小，把清单传入 `du`：

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

用这种方式扫描整个主文件夹很慢。从你放代码的文件夹开始。

## 为什么许多 node_modules 文件夹加起来小于它们各自的大小？

使用 pnpm 时，`node_modules` 中文件是硬链接到存储中唯一副本的。pnpm 的[文档](https://pnpm.io/symlinked-node-modules-structure)表示，`node_modules` 内每个包的每个文件都是到内容寻址存储的硬链接，符号链接只构建依赖图。两个有相同包的项目共享磁盘块。所以删除一个 pnpm 项目的 `node_modules` 释放很少，清单中的数字加起来可能超过你拿回的量。

npm 和 Yarn classic 是复制文件，所以每个项目的文件夹占它自己的空间。这就是为什么旧 npm 项目是大个头。

| 情况 | 删除吗？ | 会恢复什么 |
| --- | --- | --- |
| 有锁文件，无本地编辑 | 可以 | 下次安装时相同版本 |
| 无锁文件 | 保留 | 一次新安装可能选更新的版本 |
| 锁文件有未提交更改 | 先查看 | 编辑过的锁文件写明的内容 |
| pnpm 项目 | 释放很少 | 指向存储的链接，几秒内恢复 |

## LightMac 对 node_modules 的处理

LightMac 在单独界面、单独按钮上列出依赖文件夹。一键清理只在全部条件成立时才处理一个项目的文件夹：项目中没有任何文件在 90 天内变更过、没有任何东西打开项目（编辑器、终端、正在运行的 `node`）、锁文件能重新生成它们，并且里面没有你的任何东西。没有锁文件的项目从不提供，锁文件有未提交更改的项目留给你决定。移除依赖永远不碰你的源代码。LightMac 移除的内容进入废纸篓，撤销可以放回去。见[LightMac 清理的内容](/zh-cn/safety/)。

包管理器自己的缓存是分开的，单独清理：[npm、pnpm 和 Yarn 缓存](/zh-cn/folders/npm-pnpm-yarn-caches/)。另一个边工作边占满的缓存是 [Homebrew 的](/zh-cn/folders/homebrew-cache/)。每一种的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- npm，[npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci)。需要锁文件，移除已有 `node_modules`，不一致时报错。
- pnpm，[符号链接的 node_modules 结构](https://pnpm.io/symlinked-node-modules-structure)。文件是进入存储的硬链接。
