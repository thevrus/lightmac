---
title: "可以删除 Docker.raw 吗？为什么它看起来巨大却不缩小"
description: 不行。Docker.raw 是 Docker Desktop 的整个磁盘镜像，删除它会丢失每个镜像、容器和卷。Finder 显示的是它的最大大小，而不是它的实际占用。
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: 不行。它保存着 Docker Desktop 中的每个镜像、容器和卷。改为在 Docker 内部清理。
comesBack: 镜像和构建缓存会随着拉取或构建恢复。卷和你在容器中创建的任何东西都不会。
lightmac: 仅需复核，不属于“清理”。LightMac 从不删除 Docker.raw 或卷。它可以为你运行两条窄范围的清理命令。
---

不行，不要删除 Docker.raw。在 Mac 上，Docker Desktop 将其 Linux 容器和镜像保存在一个大磁盘镜像文件中，那个文件就是 Docker 的全部存储。删除它，每个镜像、容器和卷都会随之消失。如果你想要那部分空间，先在 Docker 内部清理，并查看该文件的真实大小。

## Docker.raw 在 Mac 上的位置在哪里？

Docker 的 Mac 常见问题给出文件夹 `~/Library/Containers/com.docker.docker/Data/vms/0/data`，`Docker.raw` 就在其中。当前位置显示在设置中的虚拟机资源下，你可以在那里通过“磁盘镜像位置”和“应用”更改它。Docker 警告不要在 Finder 中移动该文件，因为 Docker Desktop 可能找不到它。

如果更改过磁盘镜像位置，你 Mac 上的路径可能不同，所以在 Finder 中查找之前先看设置。我们测量的这台 Mac 没有安装 Docker，所以本页没有自己的大小测量。

## 为什么 Finder 显示 Docker.raw 巨大？

Finder 和许多其他工具报告的是文件的最大大小，而不是它实际占用的空间。磁盘镜像会随着你的使用而增长。Docker 自己的例子是一个在磁盘上占用约 2.3 GB、最大值为 64 GB 的文件。Finder 称为 64 GB 的 Docker.raw，可能只占用了其中一小部分。

想看真实数字，在数据文件夹中运行：

```
ls -klsh Docker.raw
```

第一个数字是实际使用的块数。镜像内部有什么，用 `docker system df -v`。

## 为什么清理之后文件不缩小？

清理会释放 Linux 磁盘内部的空间，然后 Docker 必须把那部分空间交还给 Mac。Docker 的常见问题表示，删除镜像会释放空间，但当文件在运行中的容器内被删除时，空间不会自动释放，并且主机可能需要几分钟才会显示变化。

要让 Docker 交还空间，常见问题给出这条命令：

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

用 `ls -klsh Docker.raw` 检查结果，不要用 Finder 的最大大小数字。

## docker system prune 会删除什么？

默认情况下，它会删除已停止的容器、没有容器使用的网络、悬空镜像和未使用的构建缓存。它会先要求确认。除非你添加标记，否则卷会保留。

| 命令 | 它删除什么 |
| --- | --- |
| `docker system df` | 什么都不删。它显示镜像、容器、卷和构建缓存占用的空间 |
| `docker image prune` | 只删悬空镜像。`-a` 增加每个没有容器使用的镜像 |
| `docker builder prune` | 构建缓存。`--filter until=168h` 将其限制为比一周更旧的缓存 |
| `docker system prune` | 已停止的容器、未使用的网络、悬空镜像、构建缓存 |
| `docker system prune --volumes` | 上述全部，再加没有容器使用的匿名卷 |

卷是数据库和其他数据存放的地方，所以除非你知道每个卷装着什么，否则别把它们包括进来。先用 `docker volume ls` 列出它们。Docker 默认清理时保留卷，以防重要数据被误删。

## 如何永久缩小 Docker.raw？

在设置虚拟机资源下降低磁盘镜像大小，会设定一个新的最大值。Docker 的常见问题说得很清楚：降低最大值会删除当前磁盘镜像，所有容器和镜像都会丢失。先备份你需要的一切，并导出你关心的数据。

所以顺序是：运行 `docker system df`，清理可回收的内容，运行回收命令，然后查看真实大小。只有当你接受从零开始使用 Docker 时，才调整大小。

## LightMac 对 Docker 的处理

Docker 属于需复核，其任何部分都不在一次点击的“清理”中。LightMac 的“开发者 > Docker”界面会从 `docker system df` 读取，显示 Docker 自己的清理能释放多少。一个按钮只运行 `docker builder prune -f --filter until=168h` 和 `docker image prune -f`，别无其他。它会先询问，因为那种清理是 Docker 自己的、永久性的：没有废纸篓，没有撤销。它从不删除 Docker.raw 或卷。

OrbStack、Colima、Lima、Tart、minikube 和 Podman 的磁盘镜像受保护，永不移除。应用的清理会处理位于 `~/.docker/buildx/cache` 的 Buildx 本地缓存，近期用过的也包括在内。`clm` 命令要等它闲置 3 天。位于 `~/.docker/models` 的 Docker Model Runner 模型留在需复核中，因为 `docker model pull` 会重新拉取它们。LightMac 自己移除的文件进入废纸篓，撤销可以放回去。完整清单见[LightMac 清理的内容](/zh-cn/safety/)。

Docker 的数据只是其中一个大的存储。[Ollama 模型](/zh-cn/folders/ollama-models/)和 [Hugging Face 下载](/zh-cn/folders/huggingface-cache/)也只能靠重新下载恢复，而 [Homebrew 的缓存](/zh-cn/folders/homebrew-cache/)是最省事的一个。每一种的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Docker，[Docker Desktop for Mac 常见问题](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。磁盘镜像路径、最大与实际大小、回收命令、调整大小。
- Docker，[docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/)。它删除什么，以及 `--volumes`。
- Docker，[清理未使用的 Docker 对象](https://docs.docker.com/engine/manage-resources/pruning/)。镜像、容器、卷和构建缓存清理，以及 `until` 过滤器。
- Docker，[docker system df](https://docs.docker.com/reference/cli/docker/system/df/)。`-v` 显示详情。
- Docker，[Docker Desktop 设置](https://docs.docker.com/desktop/settings-and-maintenance/settings/)。磁盘镜像位置和磁盘使用上限。
