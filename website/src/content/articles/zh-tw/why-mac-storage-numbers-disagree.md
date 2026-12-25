---
title: 為什麼你刪除檔案後 Mac 儲存空間仍顯示已滿
description: 垃圾桶、可清除空間與稀疏磁碟映像檔，各自改變了「空閒」的意義。以下是你今天實際能釋放哪個 Mac 儲存數字。
date: 2026-12-10
updated: 2026-12-11
---

儲存空間會把三種不同的東西稱為「已用」。只有一種是你今天能釋放的空間。垃圾桶裡仍留著它的檔案。可清除空間同時被算作可用與已用。稀疏磁碟映像檔可能看起來和它的上限一樣大，實際使用的量卻小得多。請分別看待它們。

## 為什麼刪除檔案沒有釋放任何空間？

將檔案移到垃圾桶並不會釋放磁碟。[Apple 表示空間會在垃圾桶清空時回來。](https://support.apple.com/en-us/102624)在那之前，儲存空間仍算那些檔案是正確的，而且一次停在垃圾桶的清理，還沒有完成畫面數字所暗示的工作。

清空垃圾桶之前，請先看垃圾桶裡有什麼。等待的意義在於你可以把檔案放回去。LightMac 會將它移除的東西放在那裡，因此應用程式中的「已釋放」，是垃圾桶清空時回來的空間，而不是清理完成時回來的空間。7 天後，LightMac 會刪除清理移走的項目，可在設定中關閉。

## 為什麼安裝程式說磁碟已滿，而 Finder 卻顯示還有空間？

[Apple 將人們往往混為一談的兩個詞分開了。](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac)空閒空間在實體上是開放的。可用空間是空閒空間加上可清除快取。相同的位元組可以同時是可用與已用。

這就是為什麼 Finder 看起來很寬敞，而安裝程式卻說磁碟已滿。安裝程式要求的是實體空閒空間。儲存空間回覆的是可用空間，其中包含可清除部分。兩個數字都不是故障。它們是對不同問題的答案。

你不會把「可清除部分」當成一個資料夾來清除。macOS 會在下載、複製或安裝需要空間時將它丟棄。用清理工具追趕它，當作一堆有路徑的垃圾，正是人們最後刪到從來不是快取之物的原因。在你騰出真正空間時不要碰什麼，見[Mac 清理工具絕對不能刪的東西](/zh-tw/articles/what-a-mac-cleaner-must-never-delete/)。

## 如何刪除 Time Machine 本機快照？

Time Machine 會在 Mac 上保留本機快照，讓你在備份磁碟未接上時也能還原檔案。[Apple 的頁面](https://support.apple.com/en-us/102154)（2026 年 7 月 6 日更新）指出，啟動磁碟約每小時建立一份快照，保留 24 小時，另加最後一次成功備份的一份（直到需要空間為止），以及 macOS 更新前建立的一份。

同一頁面也說，你的 Mac 會將快照空間算作可用儲存空間。快照不應阻礙下載、複製或安裝。Time Machine 會在它們老化時，以及當其他東西需要空間時刪除它們。在空閒空間充足的磁碟上，它們可以留著。

如果你想現在就讓它們消失，Apple 自己的步驟不需要 Terminal。開啟 Time Machine 設定（macOS Ventura 與更新版本在系統設定、一般、Time Machine 中）。按一下「選項」，從「備份頻率」中選擇「手動」，按一下「完成」。等待幾分鐘。把排程再開啟。Time Machine 仍記得備份磁碟。

你可以先查看。在磁碟工具程式中，選擇「顯示」，再選「顯示 APFS 快照」，選取啟動磁碟區。表格有一個「種類」欄位。Time Machine 快照與系統快照不是同一列。本文不會給出一條刪除磁碟上每一份快照的指令。僅列出它們就足以判斷是否有任何快照存在：

```
tmutil listlocalsnapshots /
```

那個指令只讀不寫。

## 為什麼 Docker.raw 這麼大？

Docker Desktop 將 Linux 容器與映像放在 Mac 上的一個磁碟映像檔中。[Docker 的 Mac 常見問題](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)指出，其他工具可能顯示那個檔案的最大大小，而非它實際使用的空間。設定、資源、高階會同時顯示兩個數字：上限，以及映像檔實際消耗的量。

Finder 常常是顯示上限的那個工具。在那裡看起來巨大的檔案，實際可能只用了其中的一小部分。在 Finder 中刪除它，會丟棄那台 Linux 虛擬機器：映像、容器與磁碟區。降低最大大小也會做同樣的事。Docker 表示目前的映像檔會被刪除，裡面的一切隨之消失。

若要查看實際可回收的量，請從一般 Terminal 視窗詢問 Docker：

```
docker system df
```

`docker system prune` 會移除已停止的容器、未使用的網路、懸空映像與建置快取。它會先詢問。除非你加上本文不會加上的旗標，否則它不會移除磁碟區，因為磁碟區存放資料庫與其他你打算保留的資料。用完就結束 Docker 是關於速度的問題，見[為什麼我的 Mac 這麼慢？](/zh-tw/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

## 該對哪個數字採取行動

| 你正在看的數字 | 包含什麼 | 你今天能做什麼 |
| --- | --- | --- |
| 儲存空間，使用垃圾桶的一次清理之後 | 仍放在垃圾桶中的檔案 | 開啟垃圾桶，檢查，清空 |
| 可用空間大於空閒空間 | 空閒空間加上可清除快取與本機快照 | 讓 macOS 在有東西需要空間時交出那些空間 |
| Finder 中一個巨大的檔案，Docker 磁碟映像檔 | 映像檔的最大大小，可能遠大於實際使用的位元組 | 在 Docker 設定中讀取實際大小。在 Docker 內執行清理（prune） |

如果啟動磁碟確實已滿，而 Mac 正因為如此變慢，那是與一個只是看起來已滿的數字不同的問題。Mac 變慢的各項檢查在上面連結的文章中。

## 來源

- Apple，[釋放 Mac 上的儲存空間](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。在你清空之前，垃圾桶會留著那些位元組。
- Apple，[在你的 Mac 上尋找與刪除檔案](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac)。空閒空間與可用空間。
- Apple，[關於 Time Machine 本機快照](https://support.apple.com/en-us/102154)。2026 年 7 月 6 日更新。快照保留多久，以及 Apple 表示如何刪除它們。
- Apple，[在磁碟工具程式中查看 APFS 快照](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac)。
- Docker 文件，[Docker Desktop for Mac 常見問題](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。最大大小與實際消耗空間之差，以及降低上限會刪除什麼。
