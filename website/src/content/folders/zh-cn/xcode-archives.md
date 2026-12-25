---
title: "可以删除 Xcode 归档吗？为什么 Apple 说保留已发布构建"
description: 只有当构建不在 App Store 或 TestFlight 上时才可以。Apple 表示应保留你分发的每个构建的归档，因为崩溃报告需要它的 dSYM。
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: 只限你从未发布过的构建。Apple 表示应保留你分发的每个构建的归档。
comesBack: 不会。归档是你只做过一次的构建。以后用同一源代码重建不会得到相同的 dSYM。
lightmac: 仅需复核，永不一键处理。LightMac 会列出归档，以及项目内部的 .xcarchive 文件，由你决定。
---

只有当你从未发布那个构建时才可以。`~/Library/Developer/Xcode/Archives` 保存你用“产品”>“归档”做出的归档，Xcode 文档中 Apple 的指示很直截了当：“你必须保留你分发的每个应用构建的 Xcode 归档。”不同于大多数开发者文件夹，没有什么能重新做出一个归档。

## Xcode 归档里有什么？

归档是你应用的一次带调试信息的构建，以 `.xcarchive` 包的形式存放。Apple 的[创建应用归档](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)表示，分发时 Xcode 会按你选的方法重新打包归档内容。归档时，[Xcode 会收集你应用的所有二进制文件和 `dSYM` 文件](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)并存放在里面。

你可以在归档组织者中看到它们：窗口 > 组织者，选择你的应用，点击“产品”下的“归档”。文件位于上面路径之下，所以 Finder 也能显示它们。

## 为什么 Apple 说保留归档？

为了崩溃报告。一个二进制与其 `dSYM` 文件由构建 UUID 绑在一起，两者只有在 UUID 完全相同时才兼容。用不同 Xcode 版本或构建设置再次构建同一源代码，UUID 就不匹配了。Apple 页面表示应保留“你分发的具体构建的 `dSYM` 文件”。

没有匹配的 dSYM，崩溃报告只是一串十六进制地址。正确的 dSYM 文件在 Mac 上时，Xcode 会为崩溃报告加上符号名称。Apple 还表示，没有归档时，“你可能无法从崩溃报告中诊断问题。”

## 哪些归档可以安全删除？

| 归档 | 可以安全删除吗？ |
| --- | --- |
| 从未上传或导出的构建 | 通常可以 |
| TestFlight 或 App Store 上的构建 | 保留，除非你把其 dSYM 另存他处 |
| 每个已发布版本的最新构建 | 保留 |
| 来自任何人都无法再运行之版本的构建 | 由你决定 |

如果你随构建上传过符号，App Store Connect 可以为它投递到崩溃组织者的崩溃报告加上符号名称。你也可以在归档组织者中选择一个归档并下载调试符号到里面，依据[Apple 的 Xcode 帮助](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)。如果现有归档缺了那些，这很有用。

丢弃归档前，检查 dSYM 与二进制是否配对：

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

UUID 匹配表示这两者属于同一组。

## 删除归档能释放多少？

取决于应用。每个归档都带一次完整构建及其符号，所以文件夹随着你发布的每个版本而增长。决定前先检查它，那条命令只会读取：

```
du -sh ~/Library/Developer/Xcode/Archives
```

我们测量的那台 Mac 上没有归档文件夹，所以本页不给大小。

## LightMac 对归档的处理

LightMac 从不一键处理归档。归档属于需复核等级：列出以便你看到，只有你选择时才移除。这涵盖 `~/Library/Developer/Xcode/Archives` 和项目内部任何 `.xcarchive`。你移除的一切进入废纸篓，撤销可以放回去，但你在废纸篓中清空的归档不会回来。“清理”可能处理什么见[LightMac 清理的内容](/zh-cn/safety/)。

其他 Xcode 文件夹清理起来更安全。[DerivedData](/zh-cn/folders/xcode-deriveddata/) 会在下次编译时重建，[设备支持](/zh-cn/folders/xcode-device-support/)会在设备连接时再次复制。每一种要等多久：见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Apple，[构建包含调试信息的应用](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。构建 UUID、保留 dSYM 文件，以及保留每个已分发归档的指示。
- Apple，[创建应用归档](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)。什么是归档，以及归档组织者。
- Apple，[使用崩溃报告和设备日志诊断问题](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs)。分发前保留归档。
- Apple，[下载调试符号](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)。Xcode 将 dSYM 文件插入所选归档。
