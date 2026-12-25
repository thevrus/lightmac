---
title: "Ollama 在 Mac 上把模型存放在哪里，可以删除吗？"
description: Ollama 将模型保存在 ~/.ollama/models。用 ollama rm 移除一个模型，以后需要时再拉取回来。不要手动删除文件，OLLAMA_MODELS 可以移动该文件夹。
date: 2026-12-18
path: ~/.ollama/models
safe: 可以，前提是你接受重新下载。用 ollama rm，不要用 Finder，这样 Ollama 自己的记录保持正确。
comesBack: 会，用 ollama pull。等待时间就是下载时间，模型体积很大。
lightmac: 仅需复核。模型从不进入一键清理。应用的清理会处理 Ollama 日志和应用缓存。
measured: 在我们一台 Mac 上（2026 年 12 月），~/.ollama/models 为 46 GB，三个模型分别为 7.7 GB、18 GB 和 23 GB
---

Ollama 在 Mac 上将模型存放在 `~/.ollama/models`。你可以移除任何一个，因为 `ollama pull` 会重新下载一个。用 `ollama rm` 做这件事，这样 Ollama 自己的清单与磁盘保持同步。

## Ollama 把模型保存在哪里？

Ollama 常见问题在 macOS 上给出 `~/.ollama/models`。在我们一台 Mac 上，该文件夹为三个模型占用 46 GB，分别为 7.7 GB、18 GB 和 23 GB，`ollama list` 显示它们全部在两个月前最后修改过。里面我们看到了 `blobs` 和 `manifests` 文件夹。数据块是以哈希命名的文件，所以你无法从 Finder 判断哪个文件属于哪个模型。

## 如何查看和移除模型？

```
ollama list
ollama rm MODEL
```

`ollama list` 显示每个模型及其大小和修改时间。`ollama rm` 帮助文本写着“移除一个模型”，接受一个或多个模型名，所以 `ollama rm gemma4` 是 Ollama 命令行文档使用的形式。

要恢复一个：

```
ollama pull MODEL
```

## 可以手动删除 blobs 文件夹中的文件吗？

不要。数据块名称是哈希，你的清单文件指向它们。手动删除一个文件可能留下这样一个模型：它仍在 `ollama list` 中显示，却无法运行。`ollama rm` 通过 Ollama 移除模型，它知道自己拥有什么。我们没有找到 Ollama 关于模型间如何共享数据块的文档，所以我们省略那个细节，只说这一句：用命令。

## 如何把模型移到另一个驱动器？

将 `OLLAMA_MODELS` 设为你想要的文件夹。Ollama 常见问题表示，如果你将 Ollama 作为 macOS 应用运行，用 `launchctl` 设置环境变量，然后重新启动应用：

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

把模型复制或重新拉取到新文件夹，因为新位置从空开始。移动之后，旧的 `~/.ollama/models` 就是要清理的文件夹。

## 移除很少用的模型值得吗？

通常值得，如果你空间不足。在那台 Mac 上三个模型占 46 GB，每个都只差一次已知大小的下载。上周打开过的模型不是该移除的那个。两个月前用过、之后再没运行的模型才是。

| 内容 | 位置 | 是否恢复 |
| --- | --- | --- |
| 模型 | `~/.ollama/models` | `ollama pull MODEL`，一次完整下载 |
| 日志 | `~/.ollama/logs` | Ollama 运行中会重新写入 |
| 应用缓存 | `~/Library/Caches/com.electron.ollama`、`~/Library/Caches/ollama` | 由应用重建 |

## LightMac 对 Ollama 的处理

模型属于需复核。它们体积大且不是缓存，所以 LightMac 会显示它们并等你来选。`~/.ollama/logs` 中的 Ollama 日志是垃圾，进入一键清理。应用的清理会处理 `~/Library/Caches/com.electron.ollama` 和 `~/Library/Caches/ollama` 中的应用缓存，近期用过的也包括在内。`clm` 命令要等它们闲置 3 天。LightMac 移除的一切进入废纸篓，撤销可以放回去。完整清单见[LightMac 清理的内容](/zh-cn/safety/)。

其他本地模型文件夹也是同样的道理：[LM Studio 模型](/zh-cn/folders/lm-studio-models/)和 [Hugging Face 缓存](/zh-cn/folders/huggingface-cache/)都等你决定。如果你也运行 Docker 的模型运行器，见 [Docker.raw](/zh-cn/folders/docker-raw/)。每个开发者文件夹的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Ollama，[常见问题](https://docs.ollama.com/faq)。macOS 上的模型位置、`OLLAMA_MODELS`，以及为 Mac 应用用 `launchctl` 设置变量。
- Ollama，[命令行参考](https://docs.ollama.com/cli)。`ollama pull`、`ollama rm`、`ollama ls`。
- 本地运行的 `ollama --help` 和 `ollama rm --help`。命令清单和 `rm` 用法行。
