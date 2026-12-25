---
title: 除了 Apple 之外，还有什么随你的 Mac 启动
description: 登录后第一分钟慢，往往是因为你要求打开的应用。这里说明如何区分登录项和残留，以及 LightMac 拒绝关闭什么。
date: 2026-12-10
updated: 2026-12-11
---

一台 Mac 登录后第一分钟很慢、之后恢复正常，往往是因为它还在打开你要求它打开的内容。Apple 维护两份清单：登录时打开的项目，以及允许在应用关闭时工作的应用。第三组，即启动代理和守护进程，从不出现在任何一份清单上。其中有些是已删除应用的残留。

## 如何查看 Mac 登录时打开什么？

打开系统设置，通用，[登录项与扩展](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)。

“登录时打开”是登录时打开的应用、文稿、文件夹和服务器。选择一项即可移除它。“App 后台活动”是应用未打开时执行工作的开关，例如检查更新或同步。这是不同的工作。一个应用可以不在“登录时打开”中，但仍在后台运行。

想看一次没有任何登录项的 Mac，[按住 Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)并点击“登录”，或者在从未看到登录窗口时，在启动进度条期间一直按住 Shift。桌面出现时松开 Shift。这次登录会跳过清单，但不会改变它。如果这次登录很快而下一次又变慢，清单就是原因。磁盘不是问题时，一台慢 Mac 的其余原因详见[我的 Mac 为什么这么慢？](/zh-cn/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

## 为什么已删除的应用仍在登录时启动？

删除应用并不总是删除它注册的助手。助手是一个小型 plist。你自己的位于 `~/Library/LaunchAgents`。适用于每个用户的位于 `/Library/LaunchAgents`。以系统身份随机器启动的位于 `/Library/LaunchDaemons`。

残留指的是这个 plist 指向的程序已经消失，而它所在的应用也未安装。它仍可能被要求启动，却无法执行工作。这些应首先关闭，然后与那个应用的其余部分一起移除。应用的其他文件如何逃过废纸篓，详见[删除 Mac 应用后会留下什么](/zh-cn/articles/what-remains-after-you-delete-a-mac-app/)。

有些 plist 在停止时（`KeepAlive`）、定时，或文件变更时再次启动。它们的代价高于只在登录时运行一次并退出的项目。记录会写明这一点。在判断某项目闲置之前，先读它。

## LightMac 列出什么，把什么留给系统设置

“我的 Mac”中的“随 Mac 启动”会读取上面三个文件夹，并跳过任何属于 Apple 自己的内容。`/System/Library` 从不读取。列表按应用分组，残留排在最前。每一行都说明它是什么、何时运行，以及记录的路径。

它不会关闭任何东西，也不会删除 plist。那唯一的按钮会打开系统设置中的“登录项与扩展”，macOS 允许你在那里更改清单。

macOS 自己的“登录项”清单在读取时需要管理员密码。LightMac 从不要求输入那个密码，所以该清单会被标注为未读，你需要在系统设置中查看它。文件权限锁住的记录也会被点名，并保持不动。

## 不要关闭什么

Apple 自己的项目不在 LightMac 的清单上，它们也不是应该实验的对象。一个你仍在使用的应用的助手，并且你认得它的工作（一次同步、一个你每天打开的菜单栏工具），应保留。关闭一个你不认识的项目，退出登录再重新登录，看看你是否需要它。然后下一个。一次翻动一堆开关，会让你分不清哪一个是这台 Mac 需要的。

如果程序已经消失，关闭该项目并不会删除 plist。移除那个文件属于已卸载应用其余部分的清理，并且进入废纸篓，而不是直接离开磁盘。

## 来源

- Apple，[登录项与扩展](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)，“登录时打开”和“App 后台活动”。
- Apple，[登录时自动打开的项目](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)。按 Shift 键跳过只对一次登录有效。
