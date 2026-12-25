---
title: "可以删除 Xcode 模拟器吗？设备与运行时，安全处理"
description: 可以，但“模拟器”一个名称下藏着两样东西。设备保存你的测试应用和数据。运行时是大的系统镜像，Xcode 能重新下载它们。
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: 大体可以。运行时是可以重新获取的下载。设备保存你放进去的应用和数据，那些不会回来。
comesBack: 运行时会从 Xcode 重新下载。被删设备可以重做一个空的。其应用和数据消失了。
lightmac: 一键清理只处理运行时已被移除、因此无法再启动的模拟器。其他模拟器都等你决定。
measured: 在我们一台 Mac 上（2026 年 12 月），CoreSimulator/Devices 在 2 个运行时（iOS 26.5 和 iOS 27.0）上的 6 个模拟器共 23 GB；最大模拟器 6.07 GB，最小 2.35 GB，Xcode 27.3
---

可以删除模拟器，但“模拟器”有两个意思，行为不同。运行时是操作系统镜像，Xcode 在你要求时都会重新下载它。设备是一部有自己应用和数据的模拟手机。删除设备更接近抹掉一部手机，而不是清空缓存。

## 模拟器设备与运行时有什么区别？

运行时是 iOS（或 watchOS、tvOS、visionOS）系统本身。设备是一个型号，如一部 iPhone，设置在某个运行时上运行。

| | 设备 | 运行时 |
| --- | --- | --- |
| 是什么 | 一部模拟手机，有其应用、设置和文件 | 设备启动时用的系统镜像 |
| 在哪里 | `~/Library/Developer/CoreSimulator/Devices`，每设备一个文件夹 | 由 Xcode 管理，不在那个文件夹里 |
| 删除后失去什么 | 你的测试应用及其数据 | 运行时里什么都不会失去。在其上构建的设备在你重新安装之前无法启动，LightMac 的“清理”随后会处理它们 |
| 用什么移除 | 设备中心，或 `simctl delete` | Xcode > 设置 > 组件，或 `simctl runtime delete` |

在我们一台 Mac 上，Devices 文件夹在 2 个运行时的 6 个模拟器上为 23 GB。最大模拟器 6.07 GB，最小 2.35 GB。`xcrun simctl runtime list` 显示这两个运行时是独立磁盘镜像，所以那 23 GB 不包括它们。

## 如何删除未用的运行时？

在 Xcode 中，选择 Xcode > 设置，点击“组件”。[Apple 文档](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)表示，Xcode 会显示每个已安装组件以及可以回收的存储量。“其他已安装平台”下，点击运行时旁的信息按钮，点击“删除”。要恢复一个，使用“获取”按钮，或对旧版本使用“添加平台”。

从终端中，先列出。列出只会读取：

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` 显示删除选项：某个具体运行时、`--notUsedSinceDays <天数>`、`--unusable` 或 `--outdated`。它还有 `--dry-run`，打印将删除什么而不删除任何东西。先运行那个。

## simctl delete unavailable 做什么？

它删除当前 Xcode 无法运行的模拟器设备。`xcrun simctl help delete` 将其描述为删除“当前 Xcode SDK 不支持的设备”。移除运行时之后，在其上构建的设备无法启动地留了下来，这条命令清掉它们。

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

第一条命令显示哪些设备被标记为不可用。同一帮助文本还列出另外两种形式。`unused-default` 移除从未用过的默认设备，`all` 移除每个设备。这样删除的设备消失了。其应用和数据不会回来。

## 删除模拟器设备安全吗？

对你的 Mac 和源代码是安全的。设备里没有源代码。你失去的是你在上面设置过的一切东西：已登录的测试账户、手动填好的数据库、播种好的应用状态。如果你能从脚本重建那一切，删除就零代价。不能的话，保留设备。

你总能再做一个新的。Apple 在[管理模拟和真实设备](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)中有记录的设备中心，可以为任何已安装运行时创建模拟器，或者 `xcrun simctl create <name> <device type> [<runtime>]` 做同样的事。新设备从空白开始。

不要手动把 CoreSimulator 文件夹拖到废纸篓。Xcode 和 `simctl` 维护设备清单，在它们背后移走的文件夹会留下指向虚无的条目。

## LightMac 对模拟器的处理

LightMac 把模拟器设备当作冷（闲置已久）处理，其一键清理只在运行时已被移除、因此无法再启动时才处理它。其他所有设备等你来选，因为它们可能保存着应用和数据。一台被 LightMac 移除的设备进入废纸篓，撤销可以放回去。

更小的模拟器文件是普通缓存。每个设备的 `data/tmp` 文件夹和 `~/Library/Logs/CoreSimulator` 是垃圾。`CoreSimulator/Caches`、`~/Library/Developer/XCPGDevices` 中的 playground 模拟器和 `~/Library/Developer/Xcode/UserData/Previews` 中的 SwiftUI 预览模拟器，都是缓存，应用的清理会处理它们，近期用过的也包括在内。`clm` 命令要等它们闲置 3 天。那个运行时的模拟器下次启动时会重建其缓存。完整清单见[LightMac 清理的内容](/zh-cn/safety/)。

相邻的 Xcode 文件夹规则不同。[DerivedData](/zh-cn/folders/xcode-deriveddata/) 是下次构建时恢复的构建输出，[设备支持](/zh-cn/folders/xcode-device-support/)在运行该系统版本的设备连接时恢复。每个要等多久，见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Apple，[下载和安装额外 Xcode 组件](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)。组件设置、可回收存储数字，和删除运行时。
- Apple，[在设备中心管理模拟和真实设备](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)。添加和移除模拟器。
- `xcrun simctl help delete`、`xcrun simctl runtime help` 和 `xcrun simctl help create`，在 macOS 上的 Xcode 27.3 中运行。上面引用的删除和运行时选项。
