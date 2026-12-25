---
title: "Can I delete the Hugging Face cache? Where models and tokens live"
description: Yes. ~/.cache/huggingface/hub holds re-downloadable models and datasets. Use hf cache rm to remove them, and leave the token file in the folder above alone.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Yes for hub, datasets and xet, which download again on next use. No for the token file next to them.
comesBack: Yes. The next time a library asks for a model or dataset it downloads it again.
lightmac: Review only. hub, datasets and xet are listed, never in one-click Clean, and the token file is never in the list.
measured: Empty on one of our Macs in December 2026 (0 bytes)
---

Yes, you can delete what is in the Hugging Face cache. `~/.cache/huggingface/hub` holds models and datasets that download again the next time something asks for them. The one file to keep is the token, which sits in the folder above it.

## Where does Hugging Face store models on a Mac?

By default in `~/.cache/huggingface/hub`. Hugging Face's docs call the folder above it `HF_HOME`, and say it holds your token and the cache. If `XDG_CACHE_HOME` is set and `HF_HOME` is not, the home becomes `$XDG_CACHE_HOME/huggingface`.

| Folder or file | Variable | What it holds |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | The parent of everything below |
| `hub` | `HF_HUB_CACHE` | Models, datasets and spaces from the Hub |
| `datasets` | `HF_DATASETS_CACHE` | Datasets loaded by the `datasets` library |
| `xet` | `HF_XET_CACHE` | Upload shards and staging data from the Xet storage layer |
| `assets` | `HF_ASSETS_CACHE` | Files that other libraries cache, such as preprocessed data |
| `token` | `HF_TOKEN_PATH` | Your access token |

The cache on the Mac we measured was empty, so there is no size figure for it. Models are routinely several GB each, which is why this folder is worth a look on a Mac that has run `transformers` or `diffusers`.

## How do I see what is in the cache?

```
hf cache ls
```

By default it groups by repository and prints the size, last accessed and last modified time. Add `--revisions` to list every snapshot. Filters take sizes and ages, such as `--filter "size>1GB"` and `--filter "accessed>30d"`. `--sort size:desc` puts the biggest first.

## How do I delete part of it safely?

Use `hf cache rm`. It takes a repo such as `model/bert-base-cased` or a revision hash, asks before it deletes, and has a preview:

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

It deletes permanently, so there is no Trash step. To clear everything not used for a year, the docs combine it with `ls`:

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

To remove one file, such as a single GGUF quantization, pass an `hf://` file URI. Hugging Face says the file is downloaded again when it is next needed.

`hf cache prune` removes revisions no branch or tag points to, leftover `.incomplete` files from interrupted downloads, and shared blobs no cached repo uses. It also takes `--dry-run`.

## Why is the cache folder full of symlinks?

Inside each repo folder, `snapshots` holds symlinks that point to files in `blobs`. A file that is the same in two revisions is stored once. That is why deleting a snapshot folder by hand can leave the blobs behind, and why `hf cache rm` is the better route. It deletes blobs only when no other cached revision uses them. Hugging Face also writes a `CACHEDIR.TAG` file so backup tools know the folder is re-downloadable.

## Can I delete the xet folder?

Yes. Hugging Face's guide says that to reclaim the space Xet uses, or to debug a cache problem, you can remove the `xet` directory entirely. It holds shards and staging data for uploads, and downloaded files stay in `hub`. If an upload was interrupted, it may have to start again.

## Can I delete the token file?

You can, but then you are logged out and gated or private models will not download until you log in again. LightMac never lists it. The file is `~/.cache/huggingface/token`, or wherever `HF_TOKEN_PATH` points. If `HF_TOKEN` is set in your environment, that value takes precedence over the file.

## What LightMac does with the Hugging Face cache

`~/.cache/huggingface/hub`, `datasets` and `xet` are in review. They are shown with their sizes and wait for you to pick, since a large model is a slow download. They are not part of one-click Clean. The token file is never in the list. Everything LightMac removes goes to the Trash, and Undo puts it back. The full list is on [What LightMac cleans](/en/safety/).

If you run models locally you probably have more than one store: [Ollama](/en/folders/ollama-models/) and [LM Studio](/en/folders/lm-studio-models/) each keep their own copy of a model you also pulled here. The wait for each is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Hugging Face, [Understand caching](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Default location, folder layout, `hf cache ls`, `rm`, `prune`, the `xet` directory, `CACHEDIR.TAG`.
- Hugging Face, [Environment variables](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
