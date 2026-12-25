---
title: "LM Studio 把模型存放在哪里，可以删除吗？"
description: 可以。LM Studio 将模型保存在 ~/.lmstudio/models 中，每个发布者和模型各占一个文件夹。用 lms get 重新下载，并在“我的模型”中更改文件夹。
date: 2026-12-18
path: ~/.lmstudio/models
safe: 可以，前提是你接受重新下载。从“我的模型”中移除模型，或删除它的文件夹。
comesBack: 会，用 lms get 或应用内下载器。等待时间就是下载时间。
lightmac: 仅需复核。模型从不进入一键清理。应用的清理会处理服务器日志和应用缓存。
measured: 在我们一台 Mac 上为空（2026 年 12 月，8 KB）
---

LM Studio 将已下载的模型保存在 `~/.lmstudio/models` 中，可以删除。每个模型都可以用应用重新下载，或用 `lms get` 下载。它们体积大，所以真正的代价是等待时间，如果你空间不足，这个文件夹值得一看。

## LM Studio 模型文件夹在哪里？

LM Studio 的导入指南给出的布局是 `~/.lmstudio/models/`，然后是一个发布者文件夹、一个模型文件夹，模型文件在里面。例子是 `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`。那布局遵循 Hugging Face 模型的命名方式。

LM Studio 文档没有把默认路径写成规则，所以到“我的模型”标签页中查看你那份副本使用的文件夹。那个标签页也是更改文件夹的地方。在我们测量的 Mac 上，`~/.lmstudio/models` 为 8 KB 且为空，所以我们没有大小数字。

LightMac 还会在第二个位置查找，`~/.cache/lm-studio/models`。那个路径是 LightMac 的细节，不是来自 LM Studio 文档。

## 如何列出磁盘上的模型？

```
lms ls
```

LM Studio 的命令行文档将其描述为列出下载到你机器上的模型，带有大小、架构和参数。`lms ls --detailed` 为每个模型显示更多，`--llm` 和 `--embedding` 按类型过滤，`--json` 供脚本使用。

## 如何重新下载一个模型？

```
lms get <model>
```

文档将 `lms get` 描述为搜索和下载。加上 `@` 和量化版本即可选择一个，例如 `llama-3.1-8b@q4_k_m`。`--gguf` 和 `--mlx` 将选项限制为一种格式。不带模型名时，它会显示工作人员精选的推荐。

## 如何删除一个模型？

在应用中删除它，或移除模型目录下它的文件夹。我们在 LM Studio 命令行文档中没有找到移除模型的 `lms` 命令，其本地模型清单涵盖聊天、获取、导入、加载、列表和进程。所以无法为你指一个。

## 如何更改模型目录？

LM Studio 下载指南表示，在“我的模型”标签页中更改模型目录。按相同布局将已有的发布者文件夹移到新目录，或重新下载。`lms ls` 读取你在那里设定的文件夹。

## LM Studio 还写入什么？

| 内容 | 位置 | 是否恢复 |
| --- | --- | --- |
| 模型 | `~/.lmstudio/models` | 会重新下载 |
| 服务器日志 | `~/.lmstudio/server-logs` | 服务器运行中会写入 |
| 应用缓存 | 在 `~/Library/Caches` 中 | 由应用重建 |

聊天走的是另一个不同的文件夹，`~/.lmstudio/conversations`，见 LM Studio 聊天文档。它们是你自己的数据，不是缓存。

## LightMac 对 LM Studio 的处理

`~/.lmstudio/models` 和 `~/.cache/lm-studio/models` 中的模型属于需复核。LightMac 会显示它们并等你决定，因为每个都是一次大下载。`~/.lmstudio/server-logs` 中的服务器日志是垃圾，进入一键清理，应用的清理会处理应用缓存，近期用过的也包括在内。`clm` 命令要等它们闲置 3 天。LightMac 移除的一切进入废纸篓，撤销可以放回去。完整清单见[LightMac 清理的内容](/zh-cn/safety/)。

你在别处也拉取过的模型会占两倍空间：见 [Ollama 模型](/zh-cn/folders/ollama-models/)和 [Hugging Face 缓存](/zh-cn/folders/huggingface-cache/)。每个开发者文件夹的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- LM Studio，[导入模型](https://lmstudio.ai/docs/app/advanced/import-model)。`~/.lmstudio/models/` 布局。
- LM Studio，[下载 LLM](https://lmstudio.ai/docs/app/basics/download-model)。在“我的模型”中更改模型目录。
- LM Studio，[lms get](https://lmstudio.ai/docs/cli/local-models/get)和[lms ls](https://lmstudio.ai/docs/cli/local-models/ls)。选项和用法。
- LM Studio，[命令行界面](https://lmstudio.ai/docs/cli)。`lms` 命令清单。
- LM Studio，[聊天](https://lmstudio.ai/docs/app/basics/chat)。对话文件夹。
