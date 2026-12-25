---
title: 为什么删除文件后 Mac 存储仍然显示已满
description: 废纸篓、可清除空间和一个稀疏磁盘镜像，各自改变了“可用”的含义。这里说明哪个 Mac 存储数字你今天真正能释放。
date: 2026-12-10
updated: 2026-12-11
---

存储空间会用“已用”一词称呼三种不同的东西。只有一种是你今天能释放的空间。废纸篓仍保存着它的文件。可清除空间既被计作可用，又被计作已用。一个稀疏磁盘镜像看起来可能有它上限那么大，实际占用却少得多。把它们分开看。

## 为什么删除文件没有释放任何空间？

把文件移到废纸篓不会释放磁盘。[Apple 表示空间在你清空废纸篓时才会回来。](https://support.apple.com/en-us/102624) 在那之前，“存储空间”正确地继续统计那些文件，而一次止于废纸篓的清理还没有完成屏幕上的数字所暗示的工作。

清空废纸篓之前先看一眼里面的内容。等待的意义就是你可以把文件放回去。LightMac 把它移除的内容放在那里，所以应用中的“已释放”指的是废纸篓清空时返还的空间，而不是清理完成时的空间。7 天后，LightMac 会删除清理移走的内容，可在设置中关闭。

## 为什么安装程序说磁盘已满，而 Finder 显示还有空间？

[Apple 区分了两个常被当作一个的词。](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) 可用空间是物理上的空闲空间。可获得空间是可用空间加上可清除缓存。同一批字节可以既可获得又已用。

这就是为什么 Finder 看起来很宽敞，而安装程序却说磁盘已满。安装程序要的是物理空闲空间。存储空间却回答了可获得空间，其中包括可清除部分。这两个数字都不是故障。它们回答的是不同问题。

你不会把“可清除”当作文件夹清空。macOS 会在下载、复制或安装需要空间时丢弃它。用清理工具追赶它，仿佛它是一堆有路径的垃圾，正是人们最终删掉从未是缓存的东西的方式。腾出真实空间时不要动什么，详见[Mac 清理工具绝不能删除什么](/zh-cn/articles/what-a-mac-cleaner-must-never-delete/)。

## 如何删除 Time Machine 本地快照？

Time Machine 将本地快照保存在 Mac 上，以便在备份磁盘未接入时恢复某个文件。[Apple 的页面](https://support.apple.com/en-us/102154)（2026 年 7 月 6 日更新）表示，启动磁盘大约每小时拍一张快照，保留 24 小时；再加上一张上次成功备份的快照，直到需要空间为止；再加上一张在 macOS 更新前拍的。

同一页面还说，你的 Mac 将快照空间计作可用存储。快照本不应阻塞下载、复制或安装。Time Machine 会随它们过期而删除它们，也会在其他内容需要空间时删除它们。在可用空间充足的磁盘上，允许它们保留。

如果你想现在就让它们消失，Apple 自己的步骤不用终端。打开 Time Machine 设置（在 macOS Ventura 及更高版本上位于系统设置，通用，Time Machine）。点击“选项”，在“备份频率”中选择“手动”，点击“完成”。等几分钟。再把计划打开。Time Machine 仍会记得备份磁盘。

你可以先看。在磁盘工具中，选择“显示”，再选“显示 APFS 快照”，并选择启动卷。表格有一列“类型”。Time Machine 快照和系统快照不是同一行。这篇文章不会给出删除磁盘上每个快照的命令。列出它们就足够判断是否存在：

```
tmutil listlocalsnapshots /
```

那条命令只会读取。

## 为什么 Docker.raw 这么大？

Docker Desktop 将 Linux 容器和镜像保存在 Mac 上的一个磁盘镜像中。[Docker 的 Mac 常见问题](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)表示，其他工具可能显示该文件的最大大小，而不是它实际占用的空间。设置，资源，高级会同时显示两个数字：上限，以及镜像实际消耗的量。

Finder 往往是显示上限的工具。在那里看起来巨大的文件，可能只用了其中一小部分。在 Finder 中删除它会丢弃这台 Linux 机器：镜像、容器和卷。降低最大大小同样如此。Docker 表示当前镜像会被删除，其中一切随之消失。

想看真正可回收的是什么，从正常终端窗口询问 Docker：

```
docker system df
```

`docker system prune` 会移除已停止的容器、未使用的网络、悬空镜像和构建缓存。它会先询问。除非你添加某个标记，否则它不会移除卷，本篇文章也不会添加那个标记，因为卷保存着数据库和其他你打算保留的数据。用完后退出 Docker 属于速度问题，详见[我的 Mac 为什么这么慢？](/zh-cn/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

## 应该对哪个数字采取行动

|| 你在看的是什么 | 它包含什么 | 你今天能做什么 |
|| --- | --- | --- |
|| 使用了废纸篓的清理之后的存储空间 | 仍放在废纸篓中的文件 | 打开废纸篓，检查它，清空它 |
|| 可获得空间，大于可用空间 | 可用空间加上可清除缓存和本地快照 | 需要空间时，让 macOS 把那部分空间交出来 |
|| Finder 中一个巨大的文件，Docker 磁盘镜像 | 镜像的最大大小，可能远高于实际使用的字节数 | 在 Docker 设置中看实际大小。在 Docker 内部清理 |

如果启动磁盘确实满了，并且 Mac 因为它变慢，那是另一个问题，不同于仅看起来满了的数字。排查一台慢 Mac 的检查项就在上面链接的文章中。

## 来源

- Apple，[在 Mac 上释放存储空间](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。清空废纸篓之前，字节数仍由废纸篓占用。
- Apple，[在 Mac 上查找和删除文件](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac)。可用空间和可获得空间。
- Apple，[关于 Time Machine 本地快照](https://support.apple.com/en-us/102154)。2026 年 7 月 6 日更新。快照保留多久，以及 Apple 表示如何删除它们。
- Apple，[在磁盘工具中查看 APFS 快照](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac)。
- Docker 文档，[Docker Desktop for Mac 常见问题](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。最大大小与实际占用空间，以及降低上限会删除什么。
