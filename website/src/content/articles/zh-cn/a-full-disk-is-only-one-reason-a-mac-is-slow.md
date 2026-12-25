---
title: 我的 Mac 为什么这么慢？磁盘过满只是其中一个原因
description: Mac 变慢有多种原因，清理工具不在其中。如何区分磁盘过满、内存压力、登录项、Spotlight 和虚拟机。
date: 2026-12-10
updated: 2026-12-11
---

Apple 列出了 Mac 运行变慢的五个原因，其中并不包括清理工具。启动磁盘空间不足、某个应用需要更多内存、某个应用不适合这台 Mac、应用一直开着，或者磁盘本身有问题。清空缓存可以返还磁盘空间。应用下次打开时会重新构建缓存。

## 哪项检查与你的变慢情况相符

做一件可以重复的事情：打开同一个项目、切换相同的应用、加载同一个文件。然后对照你看到的现象。

| 你注意到的现象 | 查看这里 | Apple 建议的做法 |
| --- | --- | --- |
| 存储空间即将用满，保存或安装时卡住 | 系统设置，通用，存储空间 | 将文件移到其他磁盘，或者删除不再需要的文件 |
| 切换应用时卡顿，内存图表为黄色或红色 | 活动监视器，内存 | 退出你没有在用的应用。红色表示这台 Mac 需要更多运行内存 |
| 登录后第一分钟最慢 | 登录项与扩展 | 关闭你不想要的项目。按住 Shift 登录一次即可跳过它们 |
| Spotlight 显示正在索引，风扇或磁盘一直繁忙 | Spotlight 窗口（Command-空格键） | 等它完成。在大磁盘上这可能需要数小时甚至数天 |
| 某个程序很忙，并且开着 Docker 或其他虚拟机 | 活动监视器，中央处理器 | 用完后退出该程序 |

下面的内容逐项说明这些检查，以及清理工具看不到的部分。

## 磁盘过满会让 Mac 变慢吗？

会，当启动磁盘即将用满时。[Apple 将启动磁盘放在首位。](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) 如果可用空间不足，就将文件移到别处，并删除不再需要的内容。存储空间设置还会建议将文件保留在 iCloud 中，并指出大文件的位置。Apple 并没有公布一个可以算作“足够”的百分比。256 GB 磁盘和 2 TB 磁盘在同样百分比占满时，并不是同一个问题。

这是空间与速度唯一相遇的地方。[Swap 使用的是启动磁盘空间](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac)，用于将数据从运行内存中移出和移回。一台既内存不足又磁盘空间不足的 Mac，没有地方存放这些数据。这时腾出空间确实能让机器变快，因为瓶颈就是磁盘。

如果你指望那些字节被释放，就清空废纸篓。在清空之前，[它们仍然占用空间。](https://support.apple.com/en-us/102624) 腾空间时不要删除什么，详见[Mac 清理工具绝不能删除的内容](/zh-cn/articles/what-a-mac-cleaner-must-never-delete/)。

## 释放运行内存会让 Mac 变快吗？

不会。Apple 表示，空闲内存本身不会让 Mac 变快。打开活动监视器，点击“内存”，先看底部的图表，再看其他数字。[Apple 的解读：](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- 绿色：这台 Mac 正在高效使用运行内存。
- 黄色：将来可能需要更多运行内存。
- 红色：需要更多运行内存。

同一指南还说，空闲或未使用的内存本身不会让电脑变快。macOS 的性能来自使用它已有的内存。已缓存文件是保存在未使用内存中的文件，目的是让重新打开应用更快。它们会一直保留，直到有其他内容覆盖它们。

所谓“释放运行内存”的工具，就是在丢弃这些已缓存文件。数字会上升。下次启动应用时，就会付出 Apple 本来想避免的代价。退出那个真正占用很大的应用。如果你的日常工作一直让内存压力保持红色，这台 Mac 要么需要更多内存，要么需要同时处理更少的工作。Apple 芯片机型通常无法事后增加运行内存。Apple 的页面建议按住 Option，打开系统信息，点击“内存”，查看“可升级内存”。

LightMac 的“我的 Mac”界面使用相同的内核信号，用三个词表示。正常：打开的应用有充足空间。繁忙：macOS 正在挤压内存以跟上进度，暂时无需处理。紧张：应用可能会变慢，关闭几个应用会有帮助。它不会替你清空内存。

## 我的 Mac 为什么登录后马上很慢？

一台 Mac 登录后第一分钟很慢、之后恢复正常，往往是因为它还在打开你要求它打开的内容。登录项包括应用、文稿、文件夹和服务器。“App 后台活动”是允许应用在未打开时工作的应用列表，例如检查更新和同步。

这两个列表都在系统设置，通用，[登录项与扩展](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)中。选择一个登录项并点击移除按钮即可将其删除。要测试没有登录项时的登录情况，[按住 Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)并点击“登录”，或者在从未看到登录窗口时，在启动进度条期间一直按住 Shift。桌面出现时松开 Shift。这次跳过只对一次登录有效，不会改变列表。启动代理、守护进程和已删除应用的残留是另一个列表，详见[除了 Apple 之外，还有什么随你的 Mac 启动](/zh-cn/articles/what-starts-with-your-mac-besides-apple/)。

LightMac 可以显示随 Mac 启动的内容，包括你已移除应用的残留。列表只读。关闭某个项目仍然要在系统设置界面中操作。

## Spotlight 正在索引，会让我的 Mac 变慢吗？

Spotlight 会在这台 Mac 上建立一个私有索引。[Apple 的页面](https://support.apple.com/en-us/102321)（2026 年 8 月 25 日更新）表示，索引会在你首次设置这台 Mac 时、软件更新后，以及数据变化时运行：新增应用、新增邮件、新增信息。数据很多时，这可能需要数小时甚至数天。后续更新索引会更快。你不使用这台 Mac、它接通电源，并且通过 Wi-Fi 或以太网连接时，它会更早完成。

此时按下 Command-空格键。如果 Spotlight 窗口顶部显示正在索引一行，就说明正在进行这项工作。让它继续。

一个整天都在变化的文件夹会让索引持续更新，因为 Apple 表示索引会随数据变化而更新。构建输出和依赖文件夹就是这类文件夹。哪些会恢复、哪些不会，详见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。变慢源于重写这些文件的工作，而不是某个可以丢弃的缓存。

登录后最初几分钟很容易误判。Howard Oakley 在 2026 年 2 月 10 日记录了运行 macOS 26.2 的 Mac mini M4 Pro 登录后约 11 分钟内 Spotlight 的进程，发现繁忙时段主要在能效核心上，同一时间还有每日 XProtect 扫描和一次初始 Time Machine 备份。[他的记录在这里。](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) 登录后 `mdworker` 短暂繁忙，本身并不意味着索引损坏。

## Docker 会让 Mac 变慢吗？

会，当它的虚拟机正在运行时。Mac 上的 Docker Desktop 在 Linux 虚拟机中运行容器。[其设置](https://docs.docker.com/desktop/settings-and-maintenance/settings/)默认将该虚拟机的内存设为这台 Mac 内存的一半。活动监视器随后会为整个客户机显示一个进程。你看不到它内部的数据库单独占一行。

[Resource Saver（资源节省程序）](https://docs.docker.com/desktop/use-desktop/resource-saver/)默认开启。在一段时间内没有容器运行后（除非你更改过，否则为 5 分钟），Docker 会停止虚拟机。Docker 表示，这能减少主机中央处理器和内存占用 2 GB 或更多。Docker 状态图标上的月亮图标表示虚拟机已停止。启动容器的命令会将其唤醒，第一个命令大约需要 3 到 10 秒。

如果 Resource Saver 已关闭，或者仍有容器在运行，虚拟机就会保持运行，无论你是否在看 Docker，这台 Mac 都要付出那部分内存。工作完成后退出 Docker Desktop。这才是速度修复方法。删除 Docker 的磁盘镜像是另一种破坏性操作：[Docker 的 Mac 常见问题](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)表示，降低磁盘镜像的最大大小会删除该镜像，并连同每个容器和镜像一起删除。其他工具报告的也是该文件的最大大小，而不是它实际占用的空间。这些存储数字如何不一致，详见[为什么删除文件后 Mac 存储仍然显示已满](/zh-cn/articles/why-mac-storage-numbers-disagree/)。

## 清理 Mac 会让它变快吗？

只有当磁盘过满时才会。清理能返还磁盘空间，前提是那些文件是真正的缓存、旧日志，或者可以重新下载的安装包。它只有在启动磁盘过满而无法正常工作的情况下才能返还速度。一台磁盘还剩一半空间但内存图表为红色的 Mac，不会因为清理工具删除了 `~/Library/Caches` 就变快。相反，被删除缓存的那些应用下次启动会更慢。

找出表格中哪一行与你面前的这台 Mac 相符。只改动那一件事。重复同样的任务。如果没有变化，那就是那一行的原因弄错了。

## 来源

- Apple，[如果你的 Mac 运行缓慢](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)。
- Apple，[在活动监视器中查看内存使用情况](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac)。Swap、已缓存文件和内存压力图表。
- Apple，[检查你的 Mac 是否需要更多运行内存](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)。绿色、黄色和红色，以及空闲内存本身并不意味着 Mac 更快的说明。
- Apple，[在 Mac 上释放存储空间](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。
- Apple，[登录项与扩展](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)。
- Apple，[登录时自动打开的项目](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)。按 Shift 键跳过。
- Apple，[关于 Spotlight 索引](https://support.apple.com/en-us/102321)。2026 年 8 月 25 日更新。
- Howard Oakley，[在后台：Spotlight 索引](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/)，2026 年 2 月 10 日。
- Docker 文档，[更改你的 Docker Desktop 设置](https://docs.docker.com/desktop/settings-and-maintenance/settings/)。内存限制默认为主机内存的一半。
- Docker 文档，[Resource Saver 模式](https://docs.docker.com/desktop/use-desktop/resource-saver/)。
- Docker 文档，[Docker Desktop for Mac 常见问题](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。磁盘镜像，以及降低其最大大小会删除什么。
