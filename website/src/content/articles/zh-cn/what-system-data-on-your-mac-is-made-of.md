---
title: 你的 Mac 上的“系统数据”是什么，如何缩小它
description: “系统数据”是 Mac 上剩余项的那一行，不是可清空的文件夹。这里是它实际包含内容的地图，以及你能碰的和不能碰的分别是哪些。
date: 2026-12-10
updated: 2026-12-11
---

“系统数据”是剩余项那一行，你要一个文件夹一个文件夹地缩小它。[Apple 表示无法按类别管理这一类别。](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) 它包含日志、缓存、虚拟内存文件、字体、插件和应用支持。它的大小随这台 Mac 的状态变化。你要处理的是它内部的真实文件夹。一个一次性勾选整行的清理工具并不知道它指的是哪个文件。

## Mac 上的“系统数据”是什么？

[Apple 的存储文章](https://support.apple.com/en-us/102624)称，“系统数据”（有时标为“其他”）是 Apple 和第三方文件占用的空间，这些文件放不进“应用程序”“文稿”“照片”或其他已命名的行。这一类别是一个测量结果。它不是 Finder 里同名的文件夹。

LightMac 的“我的 Mac”界面“什么是系统数据？”会在这台 Mac 上测量下面的文件夹。它什么都不移除。一键清理仍只处理垃圾、闲置已久和数日未用项目，每一项都有明确路径。

|| 落入这一行的内容 | 应该由谁碰它 | 详情在哪里 |
|| --- | --- | --- |
|| 缓存和日志 | 你，在确认应用会重建它们之后 | 下文，以及构建文件夹的开发者页面 |
|| 废纸篓、可清除空间、本地快照 | 大多由 macOS 处理。你自己清空废纸篓 | [为什么删除文件后 Mac 存储仍然显示已满](/zh-cn/articles/why-mac-storage-numbers-disagree/) |
|| iPhone 和 iPad 备份 | 你，从 Finder 的备份列表处理，不要按文件夹名称处理 | 下文 |
|| Docker、Xcode、模拟器、包文件夹 | 你，要清楚哪些会恢复 | [Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/) |
|| 已移除应用的支持文件 | 你，按捆绑包标识符匹配 | [删除 Mac 应用后会留下什么](/zh-cn/articles/what-remains-after-you-delete-a-mac-app/) |
|| `/System`、交换空间、其他用户的主文件夹 | 不要动它们 | 下文 |

## 删除缓存和日志安全吗？

对 `~/Library/Caches` 和 `~/Library/Logs` 是安全的。对 Application Support 不安全。`~/Library/Caches` 和 `~/Library/Logs` 是这一行里普通的内容。应用本应能承受失去缓存。下次启动时它重建缓存会慢一些。那笔交易以等待换取磁盘空间，不会让 Mac 变快。Mac 变慢和磁盘过满何时是两个不同问题，详见[我的 Mac 为什么这么慢？](/zh-cn/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

Application Support 归在同一行模糊的类别里，但它不是缓存。那里的一个数据库可能是你的邮件、聊天记录或某个图库的唯一副本。它们应保留。清单在[Mac 清理工具绝不能删除什么](/zh-cn/articles/what-a-mac-cleaner-must-never-delete/)。

## 快照、废纸篓以及既空闲又已用的空间

有三样东西会在不成为可拖出的一堆垃圾的情况下放大这一行。

废纸篓中的文件在你清空它之前仍计数。本地 Time Machine 快照被计作可用存储空间，Apple 会在它们过期或有其他内容需要空间时删除它们。可清除空间可能同时显示为已用和可用。同一批字节，两种答案。

这些都不是通过删除名为“系统数据”的文件夹来解决的，因为根本没有这样的文件夹。各自独立的数字，以及 Apple 丢弃本地快照的方法，详见[为什么删除文件后 Mac 存储仍然显示已满](/zh-cn/articles/why-mac-storage-numbers-disagree/)。

## 如何在 Mac 上删除旧的 iPhone 备份？

Finder 将备份存放在 `~/Library/Application Support/MobileSync/Backup/`。[Apple 的页面](https://support.apple.com/en-us/108809)（2026 年 10 月 20 日更新）告诉你从“前往”>“前往文件夹”打开那个文件夹。每个备份是一个以长标识符命名的目录，而不是手机的名称。这就是为什么你不要在 Finder 里挑一个扔掉。

连接设备，在 Finder 边栏中选择它，打开“通用”，点击“管理备份”。列表会显示设备和日期。删除，或者如果你想防止该备份被替换就归档它。Apple 表示已删除的备份无法恢复。删除备份不会移除手机本身上的任何内容。

一台你已不再拥有的手机的备份，而其数据存放在你现在用的手机上，就是白白占用这一行的那种备份。你仍在使用的手机的最新备份应保留，除非 iCloud 已有当前副本。

## Docker、Xcode 和你已移除的应用

DerivedData、设备符号、模拟器运行时、`node_modules` 和 Docker 的磁盘镜像体积足够大，会在开发者 Mac 上主导“系统数据”。它们不是同一种文件。有些会在下次编译时重建。归档、Docker 卷，以及没有锁文件的项目不会恢复。那个划分见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

支持文件、登录助手和一条 Homebrew 记录可能会在应用本身进入废纸篓之后留在这里。按捆绑包标识符匹配它们，并保留另一个已安装应用仍在使用的文件夹。那项检查是[删除 Mac 应用后会留下什么](/zh-cn/articles/what-remains-after-you-delete-a-mac-app/)。

## 你不动什么

`/System` 是 macOS 本身。交换空间和睡眠镜像是 Apple 计入这一类别的虚拟内存文件。它们存在是因为这台 Mac 正在运行。移除它们不是清理，提供它们的清理工具针对错了对象。

其他用户的主文件夹是他们的文件。你刻意安装的字体是你的。一个你仍在使用的应用在启动时加载的插件属于那个应用，即使存储条把它归在了“系统数据”下。

## 为什么 macOS 更新后“系统数据”变大了？

有人报告说更新后“系统数据”立刻跳升，例如 Apple 社区帖子[《Tahoe 26.2 升级后 700 GB》](https://discussions.apple.com/thread/256239409)和[《150 GB》](https://discussions.apple.com/thread/256265577)。Apple 记录了更新时发生的两件事。Time Machine 会在 [macOS 更新前拍一张本地快照](https://support.apple.com/en-us/102154)，并一直留在磁盘上，直到 Time Machine 移除它。Spotlight 会在[软件更新后重新索引](https://support.apple.com/en-us/102321)，数据很多时这可需要数小时或数天。Apple 并没有说这两件事中的任何一件能解释如此大的跳升。

让这台 Mac 接通电源放一天，再看一次存储条。如果它仍然很大，`tmutil listlocalsnapshots /` 会显示快照是否存在。它只会读取。Apple 丢弃快照的步骤详见[为什么删除文件后 Mac 存储仍然显示已满](/zh-cn/articles/why-mac-storage-numbers-disagree/)。

## 为什么什么都没删，数字也会变化

Apple 表示该类别随这台 Mac 的当前状态变化。重新启动会丢弃临时文件。[以安全模式启动](https://support.apple.com/en-us/102624)会清掉一些系统缓存，而在你工作时它们会重新生成。快照会自行过期。不需要清理工具，存储条也可能缩小；应用重建了缓存，或 Time Machine 又拍了一张快照，同一天它也可能再次变大。

如果数字很大，打开表格中与之相符的那一行。只改动那一件事。等它有时间重新计数后再看一次存储条。重新计数不是瞬时的，再对“系统数据”按一次单按钮也不会让它变快。

## 来源

- Apple，[在 Mac 上更改存储空间设置](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac)。“系统数据”无法按类别管理。它包括日志、缓存、虚拟内存文件、字体、应用支持和插件，并随这台 Mac 的状态变化。
- Apple，[在 Mac 上释放存储空间](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。“系统数据”（或“其他”）是所有不属于更具体类别的内容。安全模式会清除一些系统缓存。
- Apple，[关于 Time Machine 本地快照](https://support.apple.com/en-us/102154)。2026 年 7 月 6 日更新。快照在 macOS 更新前拍取。
- Apple，[关于 Spotlight 索引](https://support.apple.com/en-us/102321)。2026 年 8 月 25 日更新。软件更新后再次运行索引。
- Apple 社区，[Tahoe 26.2 升级后“系统数据”700GB](https://discussions.apple.com/thread/256239409)和[如何修复“系统数据”占 150GB？](https://discussions.apple.com/thread/256265577)。个人报告，不是调查。
- Apple，[查找并管理 iPhone、iPad 和 iPod touch 的备份](https://support.apple.com/en-us/108809)。2026 年 10 月 20 日更新。MobileSync 路径，以及从 Finder 中删除备份。已删除的备份无法恢复。
