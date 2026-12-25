---
title: "Where does Ollama store models on a Mac, and can I delete them?"
description: Ollama keeps models in ~/.ollama/models. Remove one with ollama rm and pull it again later. Do not delete files by hand, and OLLAMA_MODELS moves the folder.
date: 2026-12-18
path: ~/.ollama/models
safe: Yes, once you accept the download again. Use ollama rm, not Finder, so Ollama's own records stay correct.
comesBack: Yes, with ollama pull. The wait is the download, and the models are large.
lightmac: Review only. Models are never in one-click Clean. The app's Clean takes Ollama logs and its app caches.
measured: 46 GB in ~/.ollama/models on one of our Macs, three models of 7.7 GB, 18 GB and 23 GB (December 2026)
---

Ollama stores models in `~/.ollama/models` on a Mac. You can remove any of them, because `ollama pull` downloads one again. Use `ollama rm` for that, so Ollama's own list stays in step with the disk.

## Where does Ollama keep its models?

Ollama's FAQ gives `~/.ollama/models` on macOS. On one of our Macs that folder held 46 GB for three models, of 7.7 GB, 18 GB and 23 GB, and `ollama list` showed all of them last modified two months earlier. Inside it we saw `blobs` and `manifests` folders. The blobs are files named by hash, so you cannot tell from Finder which model owns which file.

## How do I see and remove models?

```
ollama list
ollama rm MODEL
```

`ollama list` shows each model with its size and when it was modified. The `ollama rm` help text reads "Remove a model" and takes one or more model names, so `ollama rm gemma4` is the form the Ollama CLI docs use.

To get one back:

```
ollama pull MODEL
```

## Can I delete files in the blobs folder by hand?

Do not. The blob names are hashes, and your manifests point at them. A file you remove by hand can leave a model that still shows up in `ollama list` and fails to run. `ollama rm` removes a model through Ollama, which knows what it owns. We could not find Ollama's documentation on how blobs are shared between models, so we leave that detail out and say only this: use the command.

## How do I move the models to another drive?

Set `OLLAMA_MODELS` to the folder you want. Ollama's FAQ says that if you run Ollama as a macOS app, set environment variables with `launchctl`, then restart the app:

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Copy or re-pull the models to the new folder, because the new location starts empty. After a move, the old `~/.ollama/models` is the folder to clear.

## Is it worth removing models I rarely use?

Usually, yes, if you are short of space. Three models took 46 GB on that Mac, and each one is a download of a known size away. A model you opened last week is not the one to remove. A model from two months ago that you have not run since is.

| What | Where | Comes back |
| --- | --- | --- |
| Models | `~/.ollama/models` | `ollama pull MODEL`, a full download |
| Logs | `~/.ollama/logs` | Written again as Ollama runs |
| App caches | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | Rebuilt by the app |

## What LightMac does with Ollama

Models are in review. They are large and not a cache, so LightMac shows them and waits for you to choose. Ollama's logs in `~/.ollama/logs` are junk and go in one-click Clean. The app's Clean takes the app caches in `~/Library/Caches/com.electron.ollama` and `~/Library/Caches/ollama`, recently used ones included. The `clm` command waits until they have been unused for 3 days. Everything LightMac removes goes to the Trash, and Undo puts it back. The full list is on [What LightMac cleans](/en/safety/).

Other local-model folders work the same way: [LM Studio models](/en/folders/lm-studio-models/) and the [Hugging Face cache](/en/folders/huggingface-cache/) both wait for you. If you run Docker's model runner too, see [Docker.raw](/en/folders/docker-raw/). The wait for every developer folder is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Ollama, [FAQ](https://docs.ollama.com/faq). Model location on macOS, `OLLAMA_MODELS`, and setting variables with `launchctl` for the Mac app.
- Ollama, [CLI reference](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` and `ollama rm --help`, run locally. Command list and the `rm` usage line.
