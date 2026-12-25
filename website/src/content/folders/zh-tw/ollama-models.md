---
title: "Ollama 在 Mac 上將模型存放在哪裡，可以刪除嗎？"
description: Ollama 將模型放在 ~/.ollama/models。用 ollama rm 移除一個模型，之後再拉取回來。不要手動刪除檔案，而且 OLLAMA_MODELS 可移動資料夾。
date: 2026-12-18
path: ~/.ollama/models
safe: 可以，一旦你接受重新下載。請用 ollama rm，而不要用 Finder，讓 Ollama 自己的記錄保持正確。
comesBack: 會，用 ollama pull。等待時間就是下載時間，而且模型很大。
lightmac: 僅供檢視。模型永遠不在一鍵清理中。應用程式的清理會移除 Ollama 記錄檔與應用程式快取。
measured: 在我們其中一台 Mac 上，~/.ollama/models 為 46 GB，三個模型分別為 7.7 GB、18 GB 與 23 GB（2026 年 12 月）
---

Ollama 在 Mac 上將模型存放在 `~/.ollama/models`。你可以移除其中任何一個，因為 `ollama pull` 會再次下載。請用 `ollama rm` 來做，讓 Ollama 自己的清單與磁碟保持同步。

## Ollama 將模型放在哪裡？

Ollama 的常見問題在 macOS 上給出了 `~/.ollama/models`。在我們其中一台 Mac 上，那個資料夾存放了三個模型共 46 GB，分別為 7.7 GB、18 GB 與 23 GB，`ollama list` 顯示它們的最後修改時間都是兩個月前。裡面我們看到了 `blobs` 與 `manifests` 資料夾。Blobs 是以雜湊命名的檔案，因此你在 Finder 中無法從檔案分辨哪個模型擁有哪個檔案。

## 如何查看並移除模型？

```
ollama list
ollama rm MODEL
```

`ollama list` 會顯示每個模型連同大小與修改時間。`ollama rm` 的說明文字寫著「移除一個模型」，接受一個或多個模型名稱，因此 `ollama rm gemma4` 是 Ollama CLI 文件使用的形式。

若要取回一個：

```
ollama pull MODEL
```

## 可以手動刪除 blobs 資料夾中的檔案嗎？

不要。Blob 名稱是雜湊，你的清單（manifest）指向它們。手動移除的檔案可能留下一個仍在 `ollama list` 中顯示、卻無法執行的模型。`ollama rm` 會透過 Ollama 移除模型，它知道自己擁有什麼。我們找不到 Ollama 文件說明 blobs 如何在模型之間共用，因此省略該細節，只說這句話：請用指令。

## 如何將模型移到另一個磁碟機？

將 `OLLAMA_MODELS` 設定為你想要的資料夾。Ollama 常見問題指出，如果你以 macOS 應用程式執行 Ollama，請用 `launchctl` 設定環境變數，然後重新啟動應用程式：

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

將模型複製或重新拉取到新資料夾，因為新位置一開始是空的。移動之後，舊的 `~/.ollama/models` 就是要清除的資料夾。

## 移除很少使用的模型值得嗎？

通常值得，如果你空間不足時尤其如此。那台 Mac 上三個模型佔了 46 GB，每一個都只差一次已知大小的下載。上週才開啟過的模型不是該移除的那一個。兩個月前用過、之後就沒再執行的模型才是。

| 內容 | 位置 | 會回來嗎 |
| --- | --- | --- |
| 模型 | `~/.ollama/models` | `ollama pull MODEL`，一次完整下載 |
| 記錄檔 | `~/.ollama/logs` | 隨 Ollama 執行再次寫入 |
| 應用程式快取 | `~/Library/Caches/com.electron.ollama`、`~/Library/Caches/ollama` | 由應用程式重建 |

## LightMac 如何處理 Ollama

模型位於待檢視。它們很大且不是快取，因此 LightMac 會顯示它們並等你選擇。`~/.ollama/logs` 中的 Ollama 記錄檔是垃圾，會進入一鍵清理。應用程式的清理會移除 `~/Library/Caches/com.electron.ollama` 與 `~/Library/Caches/ollama` 中的應用程式快取，最近用過的也包括在內。`clm` 指令會等它們未使用滿 3 天。LightMac 移除的一切都會進入垃圾桶，復原會將它放回。完整清單見[LightMac 清理的內容](/zh-tw/safety/)。

其他本機模型資料夾以相同方式運作：[LM Studio 模型](/zh-tw/folders/lm-studio-models/)與[Hugging Face 快取](/zh-tw/folders/huggingface-cache/)同樣等你處理。如果你也執行 Docker 的模型執行器，見[Docker.raw](/zh-tw/folders/docker-raw/)。每個開發者資料夾的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Ollama，[常見問題](https://docs.ollama.com/faq)。macOS 上的模型位置、`OLLAMA_MODELS`，以及用 `launchctl` 為 Mac 應用程式設定變數。
- Ollama，[CLI 參考](https://docs.ollama.com/cli)。`ollama pull`、`ollama rm`、`ollama ls`。
- 本機執行的 `ollama --help` 與 `ollama rm --help`。指令清單與 `rm` 用法行。
