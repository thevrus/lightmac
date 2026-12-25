---
title: "可以刪除 Hugging Face 快取嗎？模型與權杖存放在哪裡"
description: 可以。~/.cache/huggingface/hub 存放可重新下載的模型與資料集。請用 hf cache rm 移除它們，並不要動上層資料夾中的權杖檔案。
date: 2026-12-18
path: ~/.cache/huggingface
safe: hub、datasets 與 xet 可以，它們會在下次使用時再次下載。旁邊的權杖檔案不行。
comesBack: 會。當某個函式庫再次要求模型或資料集時，它會再次下載。
lightmac: 僅供檢視。hub、datasets 與 xet 會列出，永遠不在一鍵清理中，權杖檔案永遠不在清單中。
measured: 在我們其中一台 Mac 上為空（2026 年 12 月，0 位元組）
---

可以刪除 Hugging Face 快取中的內容。`~/.cache/huggingface/hub` 存放模型與資料集，它們會在某樣東西再次要求它們時再次下載。唯一要保留的檔案是權杖，它位於其上層資料夾中。

## Hugging Face 在 Mac 上將模型存放在哪裡？

預設在 `~/.cache/huggingface/hub`。Hugging Face 文件將其上層資料夾稱為 `HF_HOME`，並表示那裡存放你的權杖與快取。如果已設定 `XDG_CACHE_HOME` 且未設定 `HF_HOME`，主目錄會變為 `$XDG_CACHE_HOME/huggingface`。

| 資料夾或檔案 | 變數 | 它存放什麼 |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | 以下一切的上層 |
| `hub` | `HF_HUB_CACHE` | 來自 Hub 的模型、資料集與 spaces |
| `datasets` | `HF_DATASETS_CACHE` | 由 `datasets` 函式庫載入的資料集 |
| `xet` | `HF_XET_CACHE` | 來自 Xet 儲存層的上傳分片與暫存資料 |
| `assets` | `HF_ASSETS_CACHE` | 其他函式庫快取的檔案，例如預處理過的資料 |
| `token` | `HF_TOKEN_PATH` | 你的存取權杖 |

我們測量的 Mac 上該快取為空，因此沒有可供引用的大小數字。模型動輒數 GB，這就是為什麼在執行過 `transformers` 或 `diffusers` 的 Mac 上，這個資料夾值得一看。

## 如何查看快取裡有什麼？

```
hf cache ls
```

預設它會依倉庫分組，並印出大小、上次存取時間與上次修改時間。加上 `--revisions` 可列出每個快照。篩選器接受大小與年限，例如 `--filter "size>1GB"` 與 `--filter "accessed>30d"`。`--sort size:desc` 會將最大的放在最前面。

## 如何安全刪除其中的一部分？

請用 `hf cache rm`。它接受一個倉庫，例如 `model/bert-base-cased`，或一個版本雜湊，刪除前會詢問，並有預覽：

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

它會永久刪除，因此沒有垃圾桶這一步。若要清除一年未使用的全部內容，文件將它與 `ls` 結合：

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

若要移除單一檔案，例如單一 GGUF 量化版本，請傳入 `hf://` 檔案 URI。Hugging Face 表示該檔案會在下次需要時再次下載。

`hf cache prune` 會移除沒有分支或標籤指向的版本、中斷下載留下的 `.incomplete` 檔案，以及沒有任何已快取倉庫使用的共用 blob。它也接受 `--dry-run`。

## 為什麼快取資料夾裡滿是符號連結？

在每個倉庫資料夾內，`snapshots` 存放指向 `blobs` 中檔案的符號連結。兩個版本中相同的檔案只會儲存一份。這就是為什麼手動刪除快照資料夾可能留下 blobs，而為什麼 `hf cache rm` 是更好的途徑。它只有在沒有其他已快取版本使用該 blob 時才刪除 blob。Hugging Face 也會寫入 `CACHEDIR.TAG` 檔案，讓備份工具知道該資料夾可重新下載。

## 可以刪除 xet 資料夾嗎？

可以。Hugging Face 指南表示，若要回收 Xet 使用的空間，或除錯快取問題，你可以完整移除 `xet` 目錄。它存放上傳的分片與暫存資料，已下載的檔案仍留在 `hub` 中。如果一次上傳被中斷，它可能必須從頭再來。

## 可以刪除權杖檔案嗎？

可以，但那樣你會登出，而且在你重新登入之前，受限或私有模型不會下載。LightMac 永遠不會列出它。該檔案是 `~/.cache/huggingface/token`，或 `HF_TOKEN_PATH` 指向的位置。如果你的環境中已設定 `HF_TOKEN`，該值優先於檔案。

## LightMac 如何處理 Hugging Face 快取

`~/.cache/huggingface/hub`、`datasets` 與 `xet` 位於待檢視。它們會連同大小一起顯示並等你挑選，因為大型模型下載很慢。它們不屬於一鍵清理。權杖檔案永遠不在清單中。LightMac 移除的一切都會進入垃圾桶，復原會將它放回。完整清單見[LightMac 清理的內容](/zh-tw/safety/)。

如果你在本機執行模型，你可能不只一個存放處：[Ollama](/zh-tw/folders/ollama-models/)與[LM Studio](/zh-tw/folders/lm-studio-models/)各自保留一份在這裡也拉取過的模型副本。等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Hugging Face，[瞭解快取](https://huggingface.co/docs/huggingface_hub/guides/manage-cache)。預設位置、資料夾版面、`hf cache ls`、`rm`、`prune`、`xet` 目錄、`CACHEDIR.TAG`。
- Hugging Face，[環境變數](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)。`HF_HOME`、`HF_HUB_CACHE`、`HF_XET_CACHE`、`HF_ASSETS_CACHE`、`HF_TOKEN`、`HF_TOKEN_PATH`、`XDG_CACHE_HOME`。
