---
title: "Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來"
description: DerivedData、模擬器、node_modules 與 Docker 映像大多會回來。封存檔、磁碟區與缺少的鎖定檔不會。以下是每一項的等待時間。
date: 2026-12-10
updated: 2026-12-18
---

Mac 上那些大的開發者資料夾，大多會回來。有用的問題是你需要等多久，以及哪些資料夾不是快取。DerivedData 會在下次編譯時重建。`node_modules` 樹會從鎖定檔回來。Xcode 封存檔不會回來。Docker 磁碟區不會回來，沒有鎖定檔的專案也不會。

## 可以刪除 Xcode DerivedData 嗎？

可以。`~/Library/Developer/Xcode/DerivedData` 是建置輸出：編譯後的產品、索引、記錄檔與套件檢出。你的原始碼、Git 歷史與封存檔不在裡面。

Xcode 27 新增了「刪除 Derived Data」選單項目。在 [WWDC26 Xcode 實驗室](https://developer.apple.com/videos/play/wwdc2026/8013/)中，一位觀眾感謝團隊推出此功能，因為多年來都要手動刪除該資料夾。Xcode 團隊的回答值得保留：磁碟空間用盡是這樣做的一個真正理由，建置卡住也是。他們也說，他們不認為你應該必須這樣做。刪除它通常是繞過某個錯誤的做法，無論錯誤是你的還是他們的；如果同樣的失敗一再出現，你應該向他們回報，而不是養成習慣。

對你目前開啟的專案使用那個選單。如果你改在 Finder 中清除該資料夾，請先結束 Xcode。每個專案的下一次建置都是完整建置，索引也要從頭開始。這就是全部成本。

如果專案本身已經不存在，就沒有東西需要重建。LightMac 正因如此將那個 DerivedData 資料夾當作垃圾。專案仍在磁碟上的資料夾，才是需要等待的那種情況。

## 可以刪除 iOS DeviceSupport 與 Xcode 封存檔嗎？

DeviceSupport 可以。封存檔不行。`~/Library/Developer/Xcode/iOS DeviceSupport`（以及旁邊的 watchOS 資料夾）存放你插入過之裝置的除錯符號。再次插入同一台裝置時，Xcode 會再次複製它們。那是一次等待，不是遺失檔案。

封存檔是同一區域的另一個資料夾，它們不是快取。封存檔是你已匯出或上傳的建置。LightMac 在那一列上的備註是「你已出貨的建置；保留你可能還需要除錯的建置」。只有在你確定再也不需要那個建置的符號時，才丟棄一個封存檔。沒有任何東西會重建它。

## 可以刪除 iOS 模擬器嗎？

只有那些再也無法開機的模擬器可以，除非你知道其他模擬器上有什麼。一個模擬器裝置位於 `~/Library/Developer/CoreSimulator/Devices` 之下，裡面有你放上去的應用程式與資料。那更接近一支手機，而不是一個快取。LightMac 會把還能開機的模擬器留給你選擇。一個經 `simctl` 回報為不可用、其執行階段未安裝的模擬器，永遠無法開機。那一個可以安全當作冷門項目處理。

執行階段本身很大。將不再開機使用的執行階段，從 Xcode 中或以 `simctl` 一次移除一個執行階段來移除。不要把 CoreSimulator 資料夾拖到垃圾桶。僅讀取已安裝內容的清單：

```
xcrun simctl runtime list
```

## 可以刪除 node_modules 嗎？

可以，如果專案有鎖定檔。`node_modules` 資料夾是某個專案已安裝的相依性。[npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/)需要 `package-lock.json`（或 `npm-shrinkwrap.json`），會移除既有的 `node_modules` 內容，並確實安裝鎖定檔所記載的一切。它不會寫入新的鎖定檔。Yarn、pnpm 與 Bun 各有自己的鎖定檔，並做同樣的工作。等待時間就是安裝時間；第一次若套件還不在快取中，需要網路。

專案旁邊沒有鎖定檔，就表示沒有任何東西能把那棵樹以原樣放回來。LightMac 不會提供那個資料夾。鎖定檔有未提交變更的專案，也會留給你處理。相依性清單有自己的畫面與自己的按鈕。一鍵清理只有在專案中沒有任何檔案在 90 天內有變更、且沒有任何東西開著它時，才會移除專案的資料夾。細節見[可以刪除舊專案的 node_modules 嗎？](/zh-tw/folders/node-modules/)。

套件管理器的下載快取是另一個資料夾：npm 的快取、Yarn 的快取、pnpm 的儲存庫（store）。下一次安裝會再次把它填滿。刪除快取不會刪除專案的 `node_modules`，刪除 `node_modules` 也不會清空快取。同一棵樹的十份副本也可能共用磁碟區塊，因此把大小加總起來的標題數字，不是你真正能拿回的空間。

## 如何在不遺失資料的情況下釋放 Docker 空間？

映像與建置快取會在下次拉取（pull）或建置時回來。磁碟區不會。磁碟區存放資料庫與你在 Docker 內建立的其他資料。`docker system df` 會顯示可回收的量。`docker system prune` 會移除已停止的容器、未使用的網路、懸空映像與建置快取，而且會先詢問。請把磁碟區排除在那個指令之外。

磁碟映像檔 `Docker.raw` 不是其中之一。Finder 可能顯示它的最大大小，而非它使用的位元組，而且刪除它會丟棄每個映像與容器。那個區別見[為什麼你刪除檔案後 Mac 儲存空間仍顯示已滿](/zh-tw/articles/why-mac-storage-numbers-disagree/)。工作用完就結束 Docker 是關於速度的問題，見[為什麼我的 Mac 這麼慢？](/zh-tw/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

## Ollama 在哪裡儲存模型，可以刪除嗎？

[Ollama 在 Mac 上將模型儲存在 `~/.ollama/models`](https://docs.ollama.com/faq)，除非 `OLLAMA_MODELS` 指向其他地方。`ollama ls` 會列出它們。`ollama rm` 會移除一個模型。請使用它，而不是在資料夾中手動刪除檔案。模型會用 `ollama pull` 回來。它們很大，而且不是記錄檔。LightMac 不會把它們放進一鍵清理。

Hugging Face 預設將主目錄快取放在 `~/.cache/huggingface/hub`。它上方的資料夾 `~/.cache/huggingface` 是 `HF_HOME`，而[Hugging Face 表示那個資料夾存放你的權杖與快取。](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)權杖檔案是 `~/.cache/huggingface/token`。請從主目錄快取中刪除模型，或用 `hf cache rm` 刪除。權杖檔案請留在原處。

## 等待時間，一張表看完

| 項目 | 會回來嗎？ | 等待時間 |
| --- | --- | --- |
| DerivedData，專案仍在磁碟上 | 會，下次建置 | 一次完整建置與一份新索引 |
| DerivedData，專案已不存在 | 沒有東西需要重建 | 無 |
| 裝置支援符號 | 會，下次插入該裝置時 | Xcode 複製所需時間 |
| 封存檔 | 不會 | 保留任何你可能還要除錯的建置 |
| 還能開機的模擬器 | 上面的資料是你的 | 由你決定 |
| 執行階段已消失的模擬器 | 僅在你重新安裝該執行階段時 | 一次數 GB 的下載 |
| 有鎖定檔的 `node_modules` | 會 | `npm ci`，或 Yarn、pnpm、Bun 的等效指令 |
| 沒有鎖定檔的 `node_modules` | 不會 | 留著 |
| npm、Yarn 或 pnpm 快取 | 會，下次安裝 | 一次下載 |
| Docker 映像與建置快取 | 會，下次拉取或建置 | 下載或建置 |
| Docker 磁碟區 | 不會 | 留著 |
| Ollama 或 Hugging Face 模型 | 會，一次下載 | 通常很久。Hugging Face 權杖會留下 |

每個資料夾都有自己的頁面，載明確切路徑、指令與 LightMac 如何處理它們，見[資料夾](/zh-tw/folders/)。

若某一列表示該資料夾不會回來，它就不該屬於一鍵清理。清理工具即使在快取旁邊也必須拒絕的檔案，見[Mac 清理工具絕對不能刪的東西](/zh-tw/articles/what-a-mac-cleaner-must-never-delete/)。

## 來源

- Apple，[Xcode 秘訣與技巧團體實驗室](https://developer.apple.com/videos/play/wwdc2026/8013/)，WWDC26 第 8013 場。「刪除 Derived Data」選單，以及 Xcode 團隊為何寧願你不需要用它。
- npm，[npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/)。需要鎖定檔，移除既有的 `node_modules` 內容，不會改寫鎖定檔。
- Ollama，[常見問題：模型儲存在哪裡](https://docs.ollama.com/faq)。在 macOS 上為 `~/.ollama/models`。
- Hugging Face，[環境變數](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)。`HF_HOME` 存放權杖與快取。預設為 `~/.cache/huggingface`。
- Docker 文件，[Docker Desktop for Mac 常見問題](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。`docker system prune` 移除什麼，以及刪除磁碟映像檔會毀掉什麼。
