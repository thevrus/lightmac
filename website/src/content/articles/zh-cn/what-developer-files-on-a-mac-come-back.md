---
title: "Mac 上的开发者文件：哪些可以删除，哪些会恢复"
description: DerivedData、模拟器、node_modules 和 Docker 镜像大多会恢复。归档、卷和缺少锁文件则不会。这里说明每一种需要等待多久。
date: 2026-12-10
updated: 2026-12-18
---

Mac 上大多数大的开发者文件夹都会恢复。有用的问题是：你要等多久，以及哪些文件夹不是缓存。DerivedData 会在下次编译时重建。一个 `node_modules` 树会从锁文件恢复回来。Xcode 归档不会恢复。Docker 卷也不会。没有锁文件的项目同样不会。

## 可以删除 Xcode DerivedData 吗？

可以。`~/Library/Developer/Xcode/DerivedData` 是构建输出：编译好的产品、索引、日志和包检出。你的源代码、git 历史和归档都不在里面。

Xcode 27 新增了“删除 Derived Data”菜单项。在 [WWDC26 Xcode 实验室](https://developer.apple.com/videos/play/wwdc2026/8013/)中，一位观众感谢团队加入了这一项，因为他们多年来一直靠手动删除该文件夹。Xcode 团队的回答值得保留：磁盘空间不足是一个真实的理由，构建卡住也是。他们还表示，他们认为你本不应该需要这么做。删除它往往是绕过某个 bug 的办法，无论是你的 bug 还是他们的 bug，如果同样的失败再次出现，你应该向他们发送报告，而不是养成习惯。

对你已打开的项目使用该菜单。如果改为在 Finder 中清空该文件夹，请先退出 Xcode。每个项目下一次构建都是完整构建，索引重新开始。这就是全部代价。

如果项目本身已经不存在，就没有什么需要重建的了。LightMac 正因为如此把那个 DerivedData 文件夹当作垃圾处理。一个项目仍在磁盘上的文件夹，则是需要等待的那种情况。

## 可以删除 iOS DeviceSupport 和 Xcode 归档吗？

DeviceSupport 可以。归档不行。`~/Library/Developer/Xcode/iOS DeviceSupport`（以及它旁边的 watchOS 文件夹）保存你接入过的设备的调试符号。再次接入同一设备时，Xcode 会重新复制它们。这是一次等待，不是一个丢失文件。

归档是同一区域的另一个文件夹，它不是缓存。归档是你导出或上传过的构建。LightMac 在对应行上的说明是“你发布的构建；保留你可能还需要调试的那些”。只有当你确信永远不需要该构建的符号时，才丢弃一个归档。没有任何东西能重新生成它。

## 可以删除 iOS 模拟器吗？

只删除那些无法再启动的，除非你知道其他模拟器上有什么。一个模拟器设备位于 `~/Library/Developer/CoreSimulator/Devices` 之下，里面包含你放进去的应用和数据。它更接近一部手机，而不是一个缓存。LightMac 把仍能启动的模拟器留给你选择。一个被 simctl 报告为不可用、运行时未安装的模拟器，永远无法启动。那一个可以安全地当作冷（闲置已久）处理。

运行时本身体积很大。要移除某个你不再启动的运行时，请在 Xcode 中操作，或用 `simctl` 一次移除一个运行时。不要把 CoreSimulator 文件夹拖到废纸篓。仅列出已安装内容只会读取：

```
xcrun simctl runtime list
```

## 可以删除 node_modules 吗？

可以，前提是项目有锁文件。一个 `node_modules` 文件夹是一个项目的已安装依赖。[npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) 需要 `package-lock.json`（或 `npm-shrinkwrap.json`），会移除已有的 `node_modules` 内容，并精确安装锁文件中写明的内容。它不会写出新的锁文件。Yarn、pnpm 和 Bun 各有自己的锁文件，做同样的事。等待时间就是安装时间，并且在这些包尚未缓存时第一次需要网络。

项目旁边没有锁文件，就意味着没有任何办法能把那棵树恢复成原样。LightMac 不提供那个文件夹。锁文件有未提交更改的项目也留给你决定。依赖清单有自己单独的界面和按钮。一键清理只在项目中没有任何文件在 90 天内变更过、且没有任何东西打开它时，才处理一个项目的文件夹。详情见[旧项目中的 node_modules 可以删除吗？](/zh-cn/folders/node-modules/)。

包管理器的下载缓存是另一个不同的文件夹：npm 的缓存、Yarn 的缓存、pnpm 的存储。下一次安装会把它重新填满。删除缓存不会删除项目的 `node_modules`，删除 `node_modules` 也不会清空缓存。同一棵树的十个副本还可能共享磁盘块，所以把它们大小相加得出的标题数字并不是你能拿回的空间。

## 如何在不丢失数据的情况下释放 Docker 空间？

镜像和构建缓存会在你下次拉取或构建时恢复。卷不会。它们保存着你在 Docker 内部创建的数据库和其他数据。`docker system df` 会显示可回收的内容。`docker system prune` 会移除已停止的容器、未使用的网络、悬空镜像和构建缓存，并且会先询问。那条命令中不要带上卷。

磁盘镜像文件 `Docker.raw` 不属于这些。Finder 可能显示它的最大大小，而不是它使用的字节数，删除它会丢弃每个镜像和容器。这个区别详见[为什么删除文件后 Mac 存储仍然显示已满](/zh-cn/articles/why-mac-storage-numbers-disagree/)。用完后退出 Docker 属于速度问题，详见[我的 Mac 为什么这么慢？](/zh-cn/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

## Ollama 把模型存放在哪里，可以删除吗？

[Ollama 在 Mac 上将模型存放在 `~/.ollama/models`](https://docs.ollama.com/faq)，除非 `OLLAMA_MODELS` 指向其他地方。`ollama ls` 列出它们。`ollama rm` 移除一个模型。用它来替代在文件夹中手动删除文件。模型可以用 `ollama pull` 拉回来。它们体积大，而且不是日志。LightMac 不把它们放入一键清理。

Hugging Face 默认将中心缓存保存在 `~/.cache/huggingface/hub`。它上方的文件夹 `~/.cache/huggingface` 就是 `HF_HOME`，[Hugging Face 表示该文件夹保存你的令牌和缓存。](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) 令牌文件是 `~/.cache/huggingface/token`。从中心缓存中，或者用 `hf cache rm` 删除一个模型。令牌文件保持原位。

## 等待时间，一张表说清

|| 内容 | 会恢复吗？ | 等待时间 |
|| --- | --- | --- |
|| DerivedData，项目仍在磁盘上 | 会，下次构建时 | 一次完整构建和一个新索引 |
|| DerivedData，项目已不存在 | 无需重建任何东西 | 无 |
|| 设备支持符号 | 会，下次接入该设备时 | Xcode 进行复制的时间 |
|| 归档 | 不会 | 保留任何你可能还需要调试的构建 |
|| 仍能启动的模拟器 | 其上的数据属于你 | 由你自己决定 |
|| 运行时已不存在的模拟器 | 除非你重新安装该运行时 | 一次数 GB 的下载 |
|| 带锁文件的 `node_modules` | 会 | `npm ci`，或 Yarn、pnpm、Bun 的对应命令 |
|| 不带锁文件的 `node_modules` | 不会 | 保留它 |
|| npm、Yarn 或 pnpm 缓存 | 会，下次安装时 | 一次下载 |
|| Docker 镜像和构建缓存 | 会，下次拉取或构建时 | 下载或构建 |
|| Docker 卷 | 不会 | 保留它们 |
|| Ollama 或 Hugging Face 模型 | 会，一次下载 | 往往很长。Hugging Face 令牌会保留 |

每个文件夹都有自己单独的一页，写明确切路径、命令和 LightMac 的处理方式，见[文件夹](/zh-cn/folders/)。

如果一行写明该文件夹不会恢复，它就不属于一键清理。清理工具即使在缓存旁边也必须拒绝的文件，详见[Mac 清理工具绝不能删除什么](/zh-cn/articles/what-a-mac-cleaner-must-never-delete/)。

## 来源

- Apple，[Xcode 技巧与窍门分组实验室](https://developer.apple.com/videos/play/wwdc2026/8013/)，WWDC26 第 8013 场。“删除 Derived Data”菜单，以及为什么 Xcode 团队宁愿你不需要它。
- npm，[npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/)。需要锁文件，移除已有的 `node_modules` 内容，不重写锁文件。
- Ollama，[常见问题：模型存放在哪里](https://docs.ollama.com/faq)。在 macOS 上为 `~/.ollama/models`。
- Hugging Face，[环境变量](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)。`HF_HOME` 保存令牌和缓存。默认 `~/.cache/huggingface`。
- Docker 文档，[Docker Desktop for Mac 常见问题](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。`docker system prune` 移除什么，以及删除磁盘镜像会销毁什么。
