---
title: "可以删除 Xcode iOS DeviceSupport 吗？它装了什么，会回来什么"
description: 可以。DeviceSupport 文件夹是你接入过的设备符号的副本。下次那个系统版本的设备连接时，Xcode 会慢慢重新复制它们。
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: 可以。它保存你连接过的设备的符号文件，不是你的项目或归档。
comesBack: 会，在下次有一台运行该系统版本的设备连接时，从设备重新复制。之后第一次连接会更慢。
lightmac: 一键清理为每个平台保留最新系统版本，在闲置 60 天后处理旧版本。
---

可以删除 `~/Library/Developer/Xcode/iOS DeviceSupport`。它是你接入过 Xcode 的设备操作系统的调试符号缓存。你的东西不在里面。如果你再次接入一台运行该系统版本的设备，符号会重新复制，那次第一次连接会很慢。

Apple 没有记录这个文件夹，所以本页只说明该文件夹的用途和 LightMac 观察到的情况。不承诺内部细节。

## iOS DeviceSupport 里有什么？

你连接过的每个设备的每个系统版本一个文件夹，还有其他平台的同类文件夹。每个都保存该系统的符号，Xcode 在你于设备上调试应用时使用它们。你的应用调用不在你项目中的系统代码，那些符号描述了它。

| 文件夹 | 平台 |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone 和 iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | 你在上面调试过的其他 Mac |

你不会在每台 Mac 上都看到全部四个。只有你接入过某平台设备的系统上，文件夹才存在。在我们一台 Mac 上，一个都不存在，因为从未接入过真实设备。

## 删除 DeviceSupport 安全吗？

安全。这些文件是副本，设备才是原件。如果某个系统版本很旧，而你没有运行它的设备，你可能永远不再需要那个文件夹。如果需要，Xcode 会再次拉取。通常代价是 Xcode 准备设备调试时的等待。

手动清空文件夹前先退出 Xcode。这样可以避免 Xcode 往你正在移除的文件夹写入。

## 能拿回多少空间？

它为你连接的每个系统版本保存一个文件夹，所以一部经历数次更新的手机可能留下好几个。决定前先看你的有多大：

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

那条命令只会读取。没有设备还运行的那些版本文件夹才是值得移除的。最新版本是你下次连接时最可能需要的。

## LightMac 对 DeviceSupport 的处理

LightMac 保留每个平台文件夹中最新系统版本并放着不动。旧版本在闲置 60 天后进入一键清理。它们的符号缓存在 3 天后进入清理。移除的一切进入废纸篓，撤销可以放回去。

那条规则保留你大概会用的文件夹，清除你已越过的那些。“清理”可能处理什么见[LightMac 清理的内容](/zh-cn/safety/)。

## DeviceSupport 与模拟器或归档一样吗？

不一样。DeviceSupport 针对真实设备。[模拟器](/zh-cn/folders/xcode-simulators/)是另一个单独的文件夹，模拟器设备上的应用和数据不会回来。[归档](/zh-cn/folders/xcode-archives/)是你发布过的构建，Apple 告诉你保留它们。三者之中，只有 DeviceSupport 会自己回来。

每个开发者文件夹要花多久恢复，见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Apple，[构建包含调试信息的应用](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。调试符号是什么，以及调试为什么需要它们。
- Apple，[在设备中心管理模拟和真实设备](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)。真实设备与 Xcode 配对。
- Apple 没有为 DeviceSupport 文件夹本身发布页面。文件夹名称和各平台同类来自对我们自己 Mac 的检查和 LightMac 的规则。
