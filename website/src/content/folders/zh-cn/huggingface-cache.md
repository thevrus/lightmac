---
title: "可以删除 Hugging Face 缓存吗？模型和令牌存放在哪里"
description: 可以。~/.cache/huggingface/hub 保存可重新下载的模型和数据集。用 hf cache rm 删除它们，并不要动上面文件夹里的令牌文件。
date: 2026-12-18
path: ~/.cache/huggingface
safe: hub、datasets 和 xet 可以，下次使用时会重新下载。旁边的令牌文件不行。
comesBack: 会。下次有库请求模型或数据集时，它会重新下载。
lightmac: 仅需复核。hub、datasets 和 xet 会列出，永不进入一键清理，令牌文件也永不在清单中。
measured: 在我们一台 Mac 上为空（2026 年 12 月，0 字节）
---

可以删除 Hugging Face 缓存里的内容。`~/.cache/huggingface/hub` 保存模型和数据集，下次有东西请求它们时会重新下载。唯一要保留的是令牌，它位于上层文件夹中。

## Hugging Face 在 Mac 上把模型存放在哪里？

默认在 `~/.cache/huggingface/hub`。Hugging Face 文档称它上层的文件夹为 `HF_HOME`，并表示其中保存你的令牌和缓存。如果设置了 `XDG_CACHE_HOME` 且没有设置 `HF_HOME`，主目录变为 `$XDG_CACHE_HOME/huggingface`。

| 文件夹或文件 | 变量 | 保存什么 |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | 以下一切的上层 |
| `hub` | `HF_HUB_CACHE` | 来自 Hub 的模型、数据集和 Spaces |
| `datasets` | `HF_DATASETS_CACHE` | `datasets` 库加载的数据集 |
| `xet` | `HF_XET_CACHE` | 来自 Xet 存储层的上传分片和临时数据 |
| `assets` | `HF_ASSETS_CACHE` | 其他库缓存的文件，如预处理数据 |
| `token` | `HF_TOKEN_PATH` | 你的访问令牌 |

我们测量的那台 Mac 上缓存为空，所以没有大小数字。模型通常每个都有几 GB，这就是为什么在运行过 `transformers` 或 `diffusers` 的 Mac 上，这个文件夹值得一看。

## 如何查看缓存里有什么？

```
hf cache ls
```

默认按仓库分组打印，并显示大小、上次访问时间和上次修改时间。加 `--revisions` 列出每个快照。过滤器支持大小和时间，如 `--filter "size>1GB"` 和 `--filter "accessed>30d"`。`--sort size:desc` 把最大的排在前面。

## 如何安全删除其中一部分？

使用 `hf cache rm`。它接受仓库名如 `model/bert-base-cased` 或修订哈希，删除前会询问，并且有预览：

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

它永久删除，所以没有废纸篓步骤。要清除一年未使用的一切，文档将其与 `ls` 结合使用：

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

要删除单个文件，如某一个 GGUF 量化版本，传入 `hf://` 文件 URI。Hugging Face 表示，下次需要该文件时会重新下载。

`hf cache prune` 会删除没有分支或标签指向的修订、被中断下载残留的 `.incomplete` 文件，以及没有缓存仓库使用的共享数据块。它也接受 `--dry-run`。

## 为什么缓存文件夹满是符号链接？

在每个仓库文件夹内部，`snapshots` 保存着指向 `blobs` 中文件的符号链接。在两个修订里相同的文件只存一次。这就是为什么手动删除快照文件夹可能把数据块留下，以及为什么 `hf cache rm` 是更好的途径。它只在没有其他缓存修订使用它们时才删除数据块。Hugging Face 还会写入 `CACHEDIR.TAG` 文件，让备份工具知道该文件夹可重新下载。

## 可以删除 xet 文件夹吗？

可以。Hugging Face 指南表示，要回收 Xet 占用的空间，或调试缓存问题，你可以完全移除 `xet` 目录。它保存上传用的分片和临时数据，已下载的文件保留在 `hub` 中。如果一次上传被中断，它可能不得不重新开始。

## 可以删除令牌文件吗？

可以，但那样你就退出登录了，在重新登录之前，受限或私有模型无法下载。LightMac 从不列出它。该文件是 `~/.cache/huggingface/token`，或者 `HF_TOKEN_PATH` 指向的任何位置。如果环境中设置了 `HF_TOKEN`，那个值优先于文件。

## LightMac 对 Hugging Face 缓存的处理

`~/.cache/huggingface/hub`、`datasets` 和 `xet` 属于需复核。它们会连同大小一起显示，并等你来选，因为大模型下载很慢。它们不属于一键清理。令牌文件从不在清单中。LightMac 移除的一切进入废纸篓，撤销可以放回去。完整清单见[LightMac 清理的内容](/zh-cn/safety/)。

如果你在本地运行模型，你可能不止一处存储：[Ollama](/zh-cn/folders/ollama-models/)和 [LM Studio](/zh-cn/folders/lm-studio-models/)各自保存有，你在这里也拉取过的一个模型的副本。每一种的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Hugging Face，[理解缓存](https://huggingface.co/docs/huggingface_hub/guides/manage-cache)。默认位置、文件夹布局、`hf cache ls`、`rm`、`prune`、`xet` 目录、`CACHEDIR.TAG`。
- Hugging Face，[环境变量](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)。`HF_HOME`、`HF_HUB_CACHE`、`HF_XET_CACHE`、`HF_ASSETS_CACHE`、`HF_TOKEN`、`HF_TOKEN_PATH`、`XDG_CACHE_HOME`。
