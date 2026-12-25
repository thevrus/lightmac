---
title: "LM Studio 在哪裡儲存模型，可以刪除嗎？"
description: 可以。LM Studio 將模型放在 ~/.lmstudio/models，每個發行者與模型一個資料夾。用 lms get 再次下載，並在「我的模型」中更改資料夾。
date: 2026-12-18
path: ~/.lmstudio/models
safe: 可以，一旦你接受重新下載。在「我的模型」中移除模型，或刪除其資料夾。
comesBack: 會，用 lms get 或應用程式內建的下載器。等待時間就是下載時間。
lightmac: 僅供檢視。模型永遠不在一鍵清理中。應用程式的清理會移除伺服器記錄檔與應用程式快取。
measured: 在我們其中一台 Mac 上為空（2026 年 12 月，8 KB）
---

LM Studio 將已下載的模型放在 `~/.lmstudio/models`，可以刪除。每一個都可以從應用程式再次下載，或用 `lms get` 下載。模型很大，因此真正的成本是等待時間；如果你空間不足，這個資料夾值得檢查。

## LM Studio 模型資料夾在哪裡？

LM Studio 的匯入指南顯示版面為 `~/.lmstudio/models/`，接著是發行者資料夾、模型資料夾，模型檔案在其中。其範例是 `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`。那種版面遵循 Hugging Face 模型的命名方式。

LM Studio 文件沒有將預設路徑寫成規則，因此請查看「我的模型」頁籤，了解你的副本使用的資料夾。那個頁籤也是更改資料夾的地方。在我們測量的 Mac 上，`~/.lmstudio/models` 為 8 KB 且為空，因此沒有可供引用的大小數字。

LightMac 也會在第二個位置尋找：`~/.cache/lm-studio/models`。那個路徑是 LightMac 的細節，不是來自 LM Studio 文件。

## 如何列出磁碟上的模型？

```
lms ls
```

LM Studio 的 CLI 文件將它描述為列出已下載到你機器上的模型，連同大小、架構與參數。`lms ls --detailed` 每個模型顯示更多，`--llm` 與 `--embedding` 依種類篩選，`--json` 供指令碼使用。

## 如何再次下載一個模型？

```
lms get <model>
```

文件將 `lms get` 描述為搜尋與下載。加上 `@` 與量化版本可挑選一個，例如 `llama-3.1-8b@q4_k_m`。`--gguf` 與 `--mlx` 將選擇限制為一種格式。不指定模型名稱時，它會顯示工作人員精選的推薦。

## 如何刪除一個模型？

在應用程式中刪除它，或移除模型目錄下其資料夾。我們在 LM Studio 的 CLI 文件中沒有找到移除模型的 `lms` 指令，其本機模型清單涵蓋 chat、get、import、load、ls 與 ps。因此我們無法指向一個給你看。

## 如何更改模型目錄？

LM Studio 的下載指南指出，模型目錄在「我的模型」頁籤中更改。將既有的發行者資料夾以相同版面移到新目錄，或重新下載。`lms ls` 會讀取你在那裡設定的資料夾。

## LM Studio 還會寫入什麼？

| 內容 | 位置 | 會回來嗎 |
| --- | --- | --- |
| 模型 | `~/.lmstudio/models` | 再次下載 |
| 伺服器記錄檔 | `~/.lmstudio/server-logs` | 隨伺服器執行而寫入 |
| 應用程式快取 | 在 `~/Library/Caches` 中 | 由應用程式重建 |

聊天是另一個資料夾 `~/.lmstudio/conversations`，依 LM Studio 的聊天文件。它們是你自己的資料，不是快取。

## LightMac 如何處理 LM Studio

`~/.lmstudio/models` 與 `~/.cache/lm-studio/models` 中的模型位於待檢視。LightMac 會顯示它們並等你處理，因為每個都是一次大型下載。`~/.lmstudio/server-logs` 中的伺服器記錄檔是垃圾，會進入一鍵清理，應用程式的清理會移除應用程式快取，最近用過的也包括在內。`clm` 指令會等它們未使用滿 3 天。LightMac 移除的一切都會進入垃圾桶，復原會將它放回。完整清單見[LightMac 清理的內容](/zh-tw/safety/)。

你也在別處拉取過的模型會佔用兩倍空間：見[Ollama 模型](/zh-tw/folders/ollama-models/)與[Hugging Face 快取](/zh-tw/folders/huggingface-cache/)。每個開發者資料夾的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- LM Studio，[匯入模型](https://lmstudio.ai/docs/app/advanced/import-model)。`~/.lmstudio/models/` 版面。
- LM Studio，[下載 LLM](https://lmstudio.ai/docs/app/basics/download-model)。在「我的模型」中更改模型目錄。
- LM Studio，[lms get](https://lmstudio.ai/docs/cli/local-models/get)與[lms ls](https://lmstudio.ai/docs/cli/local-models/ls)。旗標與用法。
- LM Studio，[CLI](https://lmstudio.ai/docs/cli)。`lms` 指令清單。
- LM Studio，[聊天](https://lmstudio.ai/docs/app/basics/chat)。對話資料夾。
