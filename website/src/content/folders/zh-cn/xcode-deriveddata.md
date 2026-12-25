---
title: "可以删除 Xcode DerivedData 吗？它装了什么，代价是什么"
description: 可以。~/Library/Developer/Xcode/DerivedData 是构建输出。删它每个项目要付一次完整构建和一个新索引的代价，你自己的东西不在里面。
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: 可以。它保存构建输出、索引和日志。你的源代码、git 历史和归档不在里面。
comesBack: 除旧的构建和测试日志外，都能恢复。每个项目下次构建都是完整构建，索引重新开始。
lightmac: 应用的清理会处理 DerivedData，Xcode 关闭时也包括近期用过的文件夹。已删除项目的文件夹立刻处理。
measured: 在我们一台 Mac 上（2026 年 12 月），默认文件夹为 1.6 MB，同一个 Swift 包内同类输出为 1.4 GB
---

可以删除 Xcode DerivedData。`~/Library/Developer/Xcode/DerivedData` 是 Xcode 存放构建成果的地方：编译好的产品、代码索引、构建日志和 Swift 包检出。它们都不是源代码。删除它，每个项目下次构建都从零开始。这就是全部代价。

## DerivedData 里面有什么？

每个项目一个文件夹，以项目名加哈希命名，如 `MyApp-abcdefghijklmnop`。每个文件夹内部：

| 文件夹 | 保存什么 |
| --- | --- |
| `Build` | 编译好的应用、框架和中间目标文件 |
| `Index.noindex` | 代码补全、跳转定义和搜索背后的索引 |
| `Logs` | 构建、测试和运行日志，即 Xcode 报告导航器里的那些 |
| `SourcePackages` | 已检出的 Swift 包和已下载的二进制工件 |

项目文件夹旁边还有共享缓存，如 `ModuleCache.noindex` 和 `CompilationCache.noindex`。所有项目都用它们，下次构建会把它们重新填满。

## 删除 DerivedData 安全吗？

安全。除旧的构建和测试日志外，那里没有什么会丢失：构建会把一切重新写出来。如果在 Finder 中清空它，先退出 Xcode。否则 Xcode 可能正往你刚删除的文件夹里写入。

Xcode 27 新增了“删除 Derived Data”菜单项，它清空当前打开项目的那个文件夹。在 [WWDC26 Xcode 实验室](https://developer.apple.com/videos/play/wwdc2026/8013/)中，Xcode 团队给出了用它的两个充分理由：磁盘空间不足，或者构建卡住。他们还表示，用清空它来修复失败通常是在绕过 bug，反复出现的失败值得发一份 bug 报告。

## 如何删除 DerivedData？

三种方法，从最窄到最宽：

1. 在 Xcode 27 中，为当前打开的项目使用“删除 Derived Data”。
2. 要查看文件夹，到 Xcode > 设置 > 位置，点击 Derived Data 路径旁的箭头。
3. 要全部清空，退出 Xcode 并运行：

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

那条命令跳过废纸篓。在 Finder 中把文件夹拖到废纸篓做同样的事，而且可以撤销。

## 为什么我的 DerivedData 文件夹几乎是空的？

在我们一台 Mac 上，默认文件夹为 1.6 MB，只是两个共享缓存。构建输出在别处。一个在终端中构建的 Swift 包把 1.4 GB 放进了自己的 `.build/out` 文件夹，布局和 DerivedData 类似，有 `Intermediates.noindex`、`Products` 和 `ModuleCache.noindex`。`swift build --help` 给出了原因：默认构建引擎现在是 Swift Build，与 Xcode 使用的同一引擎，它写入包的 `.build` 文件夹。传入 `xcodebuild -derivedDataPath <folder>` 的构建脚本故意做同样的事。

清空 `~/Library/Developer/Xcode/DerivedData` 不碰这些文件夹。在认为自己构建缓存很小之前，在项目里找找 `.build` 文件夹和名为 `DerivedData` 的文件夹。

## 删除 DerivedData 会让 Xcode 变快吗？

本身不会。之后第一次构建会更慢，因为没有任何缓存。之后的构建恢复到通常速度。清空它能修的是损坏状态：过期索引结果、构建失败直到从零开始、预览拒绝更新。如果那不是你的问题，唯一收益是磁盘空间。

## LightMac 对 DerivedData 的处理

LightMac 读取每个 DerivedData 文件夹属于哪个项目。项目已不在磁盘上时，该文件夹永远不会被重建，所以立刻进入一键清理。项目仍存在时，只要 Xcode 开着，应用的清理就不动近期用过的文件夹。Xcode 关闭时，它可能处理近期项目的文件夹，下一次构建将是完整构建。`clm` 命令要等该文件夹闲置 3 天。LightMac 移除的一切进入废纸篓，撤销可以放回去。它可能清理的完整清单见[LightMac 清理的内容](/zh-cn/safety/)。

其他大的 Xcode 文件夹规则不同。[模拟器](/zh-cn/folders/xcode-simulators/)保存你放进去的应用和数据。[设备支持](/zh-cn/folders/xcode-device-support/)只有在你再次接入该设备时才回来，而[归档](/zh-cn/folders/xcode-archives/)永远不会回来。删除每个开发者文件夹后要等多久，见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Apple，[Xcode 技巧与窍门分组实验室](https://developer.apple.com/videos/play/wwdc2026/8013/)，WWDC26 第 8013 场。“删除 Derived Data”菜单，以及 Xcode 团队认为你应何时使用它。
- Apple，终端中的 `xcodebuild(1)` 手册页（`man xcodebuild`）。`-derivedDataPath` 设定派生数据的文件夹。
- Swift，[Swift Build](https://github.com/swiftlang/swift-build)，Xcode 背后、并且默认在 `swift build` 中的构建引擎。用 Swift 6.4 的 `swift build --help` 确认过。
