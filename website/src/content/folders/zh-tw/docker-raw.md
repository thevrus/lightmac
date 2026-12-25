---
title: "可以刪除 Docker.raw 嗎？為什麼它看起來巨大又不會縮小"
description: 不行。Docker.raw 是 Docker Desktop 的完整磁碟映像檔，刪除它會遺失每個映像、容器與磁碟區。Finder 顯示的是其最大大小，不是它實際使用的量。
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: 不行。它存放 Docker Desktop 中的每個映像、容器與磁碟區。請改在 Docker 內執行清理（prune）。
comesBack: 映像與建置快取會透過拉取（pull）或建置回來。磁碟區與你在容器內建立的任何東西都不會回來。
lightmac: 僅供檢視，不屬於「清理」。LightMac 永遠不會刪除 Docker.raw 或磁碟區。它可以替你執行兩條範圍狹窄的 prune 指令。
---

不行，不要刪除 Docker.raw。在 Mac 上，Docker Desktop 會將 Linux 容器與映像放在一個大型磁碟映像檔中，那個檔案就是 Docker 儲存的全部。刪除它，每個映像、容器與磁碟區都會隨之消失。如果你想要空間，請在 Docker 內執行清理（prune），並先讀取該檔案的真實大小。

## Docker.raw 在 Mac 上的哪裡？

Docker 的 Mac 常見問題將 `~/Library/Containers/com.docker.docker/Data/vms/0/data` 列為資料夾，`Docker.raw` 就在其中。目前的位置顯示在設定內的虛擬機器資源處，你可以在那裡用「磁碟映像檔位置」與「套用」來更改它。Docker 提醒不要在 Finder 中移動該檔案，因為 Docker Desktop 可能會跟丟它。

如果磁碟映像檔位置曾被更改，你 Mac 上的路徑可能不同，因此在 Finder 中尋找之前，請先查看設定。我們測量的那台 Mac 沒有安裝 Docker，因此本頁沒有自己的大小測量。

## 為什麼 Finder 顯示的 Docker.raw 如此巨大？

Finder 與許多其他工具回報的是該檔案的最大大小，而不是它使用的空間。磁碟映像檔會隨你的使用而成長。Docker 自己的範例是一個在磁碟上使用約 2.3 GB、最大卻是 64 GB 的檔案。Finder 稱為 64 GB 的 Docker.raw，可能只佔了其中一小部分。

若要查看真實數字，在資料資料夾中執行：

```
ls -klsh Docker.raw
```

第一個數字是實際使用的區塊數。若要看映像檔內有什麼，請用 `docker system df -v`。

## 為什麼我清理（prune）之後檔案沒有縮小？

清理會釋放 Linux 磁碟內的空間，接著 Docker 必須將那些空間交還給 Mac。Docker 的常見問題表示，刪除映像會釋放空間，但當檔案在執行中的容器內被刪除時，空間不會自動釋放，而且主機可能要花幾分鐘才會顯示出變化。

若要要求 Docker 交還空間，常見問題給出了這條指令：

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

請用 `ls -klsh Docker.raw` 而不是 Finder 的最大大小數字來核對結果。

## docker system prune 會移除什麼？

預設它會移除已停止的容器、沒有容器使用的網路、懸空映像與未使用的建置快取。它會先要求確認。磁碟區會被保留，除非你加上一個旗標。

| 指令 | 它移除什麼 |
| --- | --- |
| `docker system df` | 什麼都不移除。它顯示映像、容器、磁碟區與建置快取使用的空間 |
| `docker image prune` | 僅懸空映像。`-a` 加入每個未被任何容器使用的映像 |
| `docker builder prune` | 建置快取。`--filter until=168h` 將它限制為超過一週的快取 |
| `docker system prune` | 已停止的容器、未使用的網路、懸空映像、建置快取 |
| `docker system prune --volumes` | 上述全部，加上沒有容器使用的匿名磁碟區 |

磁碟區是資料庫與其他資料存放的地方，因此除非你知道每一個裝著什麼，否則請把它們排除在外。先用 `docker volume ls` 列出它們。Docker 將它們排除在預設清理之外，以免重要資料被意外刪除。

## 如何永久讓 Docker.raw 變小？

在設定內的虛擬機器資源處降低磁碟映像檔大小，會設定一個新的最大值。Docker 的常見問題清楚說明了代價：降低最大值會刪除目前的磁碟映像檔，所有容器與映像都會遺失。請先備份你需要的任何東西，並匯出你關心的每個磁碟區資料。

所以順序是：執行 `docker system df`、清理可回收的部分、執行回收指令，然後查看真實大小。只有在你接受從零開始使用 Docker 時，才調整大小。

## LightMac 如何處理 Docker

Docker 位於待檢視分類，沒有任何部分屬於一鍵清理。LightMac 的「開發者」>「Docker」畫面會顯示 Docker 自己的清理會釋放多少，讀取自 `docker system df`。一個按鈕會確實執行 `docker builder prune -f --filter until=168h` 與 `docker image prune -f`，別無其他。它會先詢問，因為那次清理是 Docker 自己的而且是永久的：沒有垃圾桶，沒有復原。它永遠不會刪除 Docker.raw 或磁碟區。

OrbStack、Colima、Lima、Tart、minikube 與 Podman 的磁碟映像檔受保護，永遠不移除。應用程式的清理會移除位於 `~/.docker/buildx/cache` 的 Buildx 本機快取，最近用過的也包括在內。`clm` 指令會等它未使用滿 3 天。位於 `~/.docker/models` 的 Docker Model Runner 模型會留在待檢視，因為 `docker model pull` 會再次下載它們。LightMac 自己移除的檔案會進入垃圾桶，復原會將它們放回。完整清單見[LightMac 清理的內容](/zh-tw/safety/)。

Docker 的資料只是大儲存庫之一。[Ollama 模型](/zh-tw/folders/ollama-models/)與[Hugging Face 下載](/zh-tw/folders/huggingface-cache/)同樣只能靠重新下載回來，而[Homebrew 快取](/zh-tw/folders/homebrew-cache/)是最便宜的一種。每一項的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Docker，[Docker Desktop for Mac 常見問題](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。磁碟映像檔路徑、最大值與實際大小、回收指令、調整大小。
- Docker，[docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/)。它移除什麼，以及 `--volumes`。
- Docker，[清理未使用的 Docker 物件](https://docs.docker.com/engine/manage-resources/pruning/)。映像、容器、磁碟區與建置快取的清理，以及 `until` 篩選器。
- Docker，[docker system df](https://docs.docker.com/reference/cli/docker/system/df/)。`-v` 看詳細資料。
- Docker，[Docker Desktop 設定](https://docs.docker.com/desktop/settings-and-maintenance/settings/)。磁碟映像檔位置與磁碟用量上限。
