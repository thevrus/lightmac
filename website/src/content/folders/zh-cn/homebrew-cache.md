---
title: "可以删除 Homebrew 缓存吗？brew cleanup 及它存放在哪里"
description: 可以。~/Library/Caches/Homebrew 只保存下载内容。运行 brew cleanup，加 --prune=all 清空它，先用 -n 看看会删除什么。
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: 可以。它保存已下载的瓶子包、cask 和元数据。已安装的软件位于别处。
comesBack: 一次下载，下次你重新安装或升级某个被删除文件的包时。
lightmac: 应用的清理会处理 Homebrew 下载内容（downloads 和 Cask），近期用过的也包括在内。
measured: 在我们一台 Mac 上，~/Library/Caches/Homebrew 为 2.7 GB，其中 downloads 为 2.3 GB（2026 年 12 月）
---

可以删除 Homebrew 缓存。`~/Library/Caches/Homebrew` 保存 Homebrew 下载的文件，所以删掉它们之后，如果你以后重装那个包，需要重新下载一次。你已安装的公式和 cask 在 Homebrew 前缀中，不在这个文件夹里。清空它最安全的方式是 Homebrew 自己的 `brew cleanup`。

## Homebrew 缓存的位置在哪里？

询问 Homebrew：

```
brew --cache
```

在 macOS 上默认是 `~/Library/Caches/Homebrew`。[Homebrew 手册页](https://docs.brew.sh/Manpage)表示 `$HOMEBREW_CACHE` 可以设定它（“将此目录用作下载缓存”），所以若答案不同，说明设置了该变量。在我们一台 Mac 上，该文件夹为 2.7 GB，其中 2.3 GB 在 `downloads` 中。

## brew cleanup 删除什么？

根据 `brew help cleanup`，它会删除所有公式和 cask 的陈旧锁文件和过期下载，以及已安装公式的旧版本。后面带上名称时，它只对那些包这样做。它还会删除超过 120 天的下载内容。你可以用 `$HOMEBREW_CLEANUP_MAX_AGE_DAYS` 更改该上限。

普通的 `brew cleanup` 故意保守。近期下载的、或当前已安装版本对应的下载内容可能会保留。

## 如何释放最多的空间？

按这个顺序使用选项：

| 命令 | 它做什么 |
| --- | --- |
| `brew cleanup -n` | 预演。显示将删除的内容，不删除任何东西。 |
| `brew cleanup` | 上面描述的标准清理。 |
| `brew cleanup --prune=all` | 删除所有缓存文件。`--prune=<天数>` 删除比该天数更旧的缓存文件。 |
| `brew cleanup -s` | 清洗缓存，包括最新版本的下载内容。已安装公式和 cask 的下载仍会保留。 |
| `brew cleanup --prune-prefix` | 只清理前缀中的符号链接和目录，不删除其他文件。 |

先运行 `brew cleanup -n`。`-n` 是 `--dry-run` 的简写，也是这里唯一不会让你付出代价的命令。

如果你想让整个文件夹消失，同样的帮助文本给出了 `rm -rf "$(brew --cache)"`。它跳过废纸篓，而上面的普通命令以更低的风险完成同样的工作。

## Homebrew 会自己清理吗？

部分会。在 `brew install`、`brew upgrade` 和 `brew reinstall` 之后，除非设置了 `$HOMEBREW_NO_INSTALL_CLEANUP`，否则 Homebrew 会为它碰过的包运行清理。在 `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS` 的天数之后还会运行一次完整清理，该变量默认 30。因为这些运行都与安装和升级相关，在很少使用 `brew` 的 Mac 上，旧下载会保留很长时间。缓存就是这样达到数 GB 的。

## 删除并重装会怎样？

什么都不会坏。Homebrew 会重新下载瓶子包或 cask 文件。你付出的是下载时间。

## LightMac 对 Homebrew 缓存的处理

LightMac 将 `~/Library/Caches/Homebrew/downloads` 和 `Cask` 文件夹当作可以重新获取的下载内容，应用的清理会处理它们，近期用过的也包括在内。`clm` 命令要等它们闲置 3 天。它移除的一切进入废纸篓，撤销可以放回去。清理永远不会运行 `brew install`、`uninstall` 或 `upgrade`。它可能清理什么见[LightMac 清理的内容](/zh-cn/safety/)。

其他包缓存各有自己的一页：[npm、pnpm 和 Yarn](/zh-cn/folders/npm-pnpm-yarn-caches/)、[Gradle、Cargo 和 Maven](/zh-cn/folders/gradle-cargo-maven-caches/)。每一种的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Homebrew，[手册页](https://docs.brew.sh/Manpage)。`brew cleanup` 选项、`brew --cache`、`HOMEBREW_CACHE`、`HOMEBREW_CLEANUP_MAX_AGE_DAYS`、`HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`、`HOMEBREW_NO_INSTALL_CLEANUP`。
- 本地核查：`brew help cleanup`、`brew --cache`、`du -sh`。
