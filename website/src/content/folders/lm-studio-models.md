---
title: "Where does LM Studio store models, and can I delete them?"
description: Yes. LM Studio keeps models in ~/.lmstudio/models, one folder per publisher and model. Download them again with lms get, and change the folder in My Models.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Yes, once you accept the download again. Remove a model from My Models, or delete its folder.
comesBack: Yes, with lms get or the in-app downloader. The wait is the download.
lightmac: Review only. Models are never in one-click Clean. The app's Clean takes server logs and app caches.
measured: Empty on one of our Macs in December 2026 (8 KB)
---

LM Studio keeps downloaded models in `~/.lmstudio/models`, and yes, you can delete them. Each one downloads again from the app or with `lms get`. They are large, so the real cost is the wait, and the folder is worth checking if you are short of space.

## Where is the LM Studio models folder?

LM Studio's import guide shows the layout as `~/.lmstudio/models/`, then a publisher folder, a model folder, and the model file inside. Its example is `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. That layout follows how models from Hugging Face are named.

LM Studio's docs do not state the default path as a rule, so check the My Models tab for the folder your copy uses. The tab is also where the folder is changed. On the Mac we measured, `~/.lmstudio/models` was 8 KB and empty, so we have no size figure.

LightMac looks in a second place too, `~/.cache/lm-studio/models`. That path is a LightMac detail and is not from LM Studio's docs.

## How do I list the models on disk?

```
lms ls
```

LM Studio's CLI docs describe it as listing the models downloaded to your machine, with size, architecture and parameters. `lms ls --detailed` shows more per model, `--llm` and `--embedding` filter by kind, and `--json` is for scripts.

## How do I download a model again?

```
lms get <model>
```

The docs describe `lms get` as search and download. Add `@` and a quantization to pick one, for example `llama-3.1-8b@q4_k_m`. `--gguf` and `--mlx` limit the choices to one format. With no model name it shows staff-picked recommendations.

## How do I delete a model?

Delete it in the app, or remove its folder under the models directory. We did not find an `lms` command for removing a model in LM Studio's CLI docs, whose local-model list covers chat, get, import, load, ls and ps. So we cannot point you to one.

## How do I change the models directory?

LM Studio's download guide says you change the models directory in the My Models tab. Move the existing publisher folders into the new directory in the same layout, or download again. `lms ls` reads the folder you set there.

## What else does LM Studio write?

| What | Where | Comes back |
| --- | --- | --- |
| Models | `~/.lmstudio/models` | Download again |
| Server logs | `~/.lmstudio/server-logs` | Written as the server runs |
| App caches | In `~/Library/Caches` | Rebuilt by the app |

Chats are a different folder, `~/.lmstudio/conversations`, per LM Studio's chat docs. They are your own data and not a cache.

## What LightMac does with LM Studio

Models in `~/.lmstudio/models` and `~/.cache/lm-studio/models` are in review. LightMac shows them and waits for you, because each one is a large download. Server logs in `~/.lmstudio/server-logs` are junk and go in one-click Clean, and the app's Clean takes app caches, recently used ones included. The `clm` command waits until they have been unused for 3 days. Everything LightMac removes goes to the Trash, and Undo puts it back. The full list is on [What LightMac cleans](/en/safety/).

A model you also pulled elsewhere takes space twice: see [Ollama models](/en/folders/ollama-models/) and the [Hugging Face cache](/en/folders/huggingface-cache/). The wait for each developer folder is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- LM Studio, [Import models](https://lmstudio.ai/docs/app/advanced/import-model). The `~/.lmstudio/models/` layout.
- LM Studio, [Download an LLM](https://lmstudio.ai/docs/app/basics/download-model). Changing the models directory in My Models.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) and [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Flags and usage.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). The list of `lms` commands.
- LM Studio, [Chat](https://lmstudio.ai/docs/app/basics/chat). The conversations folder.
