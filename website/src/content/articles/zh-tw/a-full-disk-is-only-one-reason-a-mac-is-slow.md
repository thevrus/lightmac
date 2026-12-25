---
title: 為什麼我的 Mac 這麼慢？磁碟已滿只是其中一個原因
description: 一台 Mac 變慢有一串可能原因，清理工具不在其中。如何分辨磁碟已滿、記憶體壓力、登入項目、Spotlight 與虛擬機器的問題。
date: 2026-12-10
updated: 2026-12-11
---

Apple 列出了 Mac 執行變慢的五個原因。清理工具不在其中：啟動磁碟空間太少、某個應用程式需要更多記憶體、某個應用程式不適合這台 Mac、應用程式開著沒關，或是磁碟本身有問題。清掉快取能還回磁碟空間。應用程式下次開啟時會重建快取。

## 哪一項檢查符合你的變慢情況

做一件你可以重複的事：開啟同一個專案、切換相同的應用程式、載入同一個檔案。然後對照你所看到的。

| 你注意到的現象 | 查看這裡 | Apple 建議的做法 |
| --- | --- | --- |
| 儲存空間幾乎已滿，存檔或安裝時卡住 | 系統設定、一般、儲存空間 | 將檔案移到其他磁碟，或刪除不再需要的檔案 |
| 切換應用程式時頓住，記憶體圖表是黃色或紅色 | 活動監視器、記憶體 | 結束你沒在用的應用程式。紅色表示這台 Mac 需要更多 RAM |
| 登入後第一分鐘最慢 | 登入項目與擴充功能 | 關閉你不想要的項目。登入時按住 Shift 一次即可略過它們 |
| Spotlight 顯示「正在建立索引」，風扇或磁碟持續忙碌 | Spotlight 視窗（Command-Space） | 放著別管。在容量大的磁碟上，這可能要花幾個小時，甚至幾天 |
| 某個程式很忙，而且 Docker 或其他虛擬機器開著 | 活動監視器、CPU | 用完就結束那個程式 |

下方的每一列都是其中一項檢查，並補上清理工具看不到的部分。

## 磁碟已滿會讓 Mac 變慢嗎？

會，當啟動磁碟幾乎已滿時就是如此。[Apple 將啟動磁碟列為第一項。](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)如果可用空間不足，就將檔案移到別處，並刪除不再需要的檔案。儲存空間設定也可以建議將檔案保留在 iCloud 中，並列出大型檔案。Apple 沒有公開一個可算作「足夠」的百分比。256 GB 磁碟和 2 TB 磁碟在同樣的已滿百分比下，不是同一個問題。

這是空間與速度唯一交會的地方。[Swap 使用的是啟動磁碟空間](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac)，用於把資料從 RAM 移出再移回。一台 Mac 如果同時記憶體不足又磁碟空間不足，就沒有地方放這些資料。這時騰出空間確實能讓機器變快，因為瓶頸在磁碟上。

如果你指望那些位元組能還回來，就清空垃圾桶。在你清空之前，[它們仍算已使用。](https://support.apple.com/en-us/102624)騰出空間時哪些內容不要刪，見[Mac 清理工具絕對不能刪的東西](/zh-tw/articles/what-a-mac-cleaner-must-never-delete/)。

## 釋放 RAM 會讓 Mac 變快嗎？

不會。Apple 表示，單靠釋放記憶體並不會讓 Mac 變快。請開啟活動監視器，按一下「記憶體」，先看底部的圖表，再看其他任何數字。[Apple 的解讀方式：](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- 綠色：這台 Mac 正有效率地使用 RAM。
- 黃色：最終可能需要更多 RAM。
- 紅色：需要更多 RAM。

同一份指南也說，單靠有空閒或未使用的記憶體，並不會讓電腦變快。macOS 是靠使用手邊已有的記憶體來獲得效能。快取檔案是保留在原本未使用記憶體中的檔案，讓重新開啟應用程式更快。它們會一直留著，直到有其他內容覆寫它們。

聲稱能「釋放 RAM」的工具，就是把那些快取檔案丟掉。數字變高了。下次啟動時，就要付出 Apple 本想避免的成本。請結束那個真正佔用很大的應用程式。如果你的日常工作一直維持紅色壓力，這台 Mac 就需要更多記憶體，或是一次少做一點工作。在 Apple silicon 上，一般無法事後再加裝 RAM。Apple 的頁面說，按住 Option，開啟系統資訊，按一下「記憶體」，查看「可升級記憶體」。

LightMac 的「我的 Mac」畫面使用同一個核心訊號，用三個詞表示。正常：目前開啟的應用程式還有充足空間。忙碌：macOS 正擠壓記憶體以跟上進度，但還無需做任何事。緊繃：應用程式可能會變慢，關閉幾個會有幫助。它不會幫你清空記憶體。

## 為什麼我的 Mac 在登入後馬上很慢？

一台 Mac 登入後第一分鐘很慢，之後就沒事了，通常是因為它還在開啟你要求它開啟的項目。登入項目包括應用程式、文件、資料夾與伺服器。App 背景活動是允許應用程式在未開啟時工作的清單，例如檢查更新、同步。

這兩份清單都在系統設定、一般、[登入項目與擴充功能](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)中。移除登入項目時，先選取它，再按一下移除按鈕。若要測試一次沒有任何登入項目的登入體驗，[按住 Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)並按一下「登入」，或者如果你從未看到登入視窗，就在開機進度條期間全程按住 Shift。桌面出現時放開 Shift。這次略過只適用於這一次登入，不會改變清單。啟動代理程式、守護程式，以及已刪除應用程式的殘留項目，是另一份清單，見[除了 Apple 之外，還有哪些項目會隨你的 Mac 一起啟動](/zh-tw/articles/what-starts-with-your-mac-besides-apple/)。

LightMac 可以顯示哪些項目會隨 Mac 一起啟動，包括你已移除的應用程式殘留項目。該清單為唯讀。關閉某個項目的操作，仍然在那個系統設定畫面中進行。

## Spotlight 正在建立索引，所以我的 Mac 才慢嗎？

Spotlight 會在 Mac 上建立一份專屬索引。[Apple 的頁面](https://support.apple.com/en-us/102321)（2026 年 8 月 25 日更新）指出，索引會在你第一次設定這台 Mac 時、軟體更新後，以及資料變更時執行，例如新增應用程式、新郵件或新訊息。資料量大時可能要花幾個小時，甚至幾天。之後的更新會更快。當你沒有在使用這台 Mac、Mac 接著電源，且透過 Wi-Fi 或乙太網路連線時，索引完成得更快。

在此期間按下 Command-Space。Spotlight 視窗頂部若出現一行索引進度，就表示問題在這裡。放著別管。

一個整天都在變動的資料夾會讓索引持續更新，因為 Apple 說索引會隨資料變更而更新。建置輸出與相依性資料夾就是這類資料夾。哪些內容會回來、哪些不會，見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。變慢屬於那些不斷重寫它們的工作，不屬於一個你可以丟掉的快取。

登入後最初幾分鐘很容易誤判。Howard Oakley 在 2026 年 2 月 10 日，於一台執行 macOS 26.2 的 Mac mini M4 Pro 上，記錄了登入後約 11 分鐘的 Spotlight 行程，發現忙碌時段大多落在效率核心上，同一時段還有每日 XProtect 掃描與一次初始 Time Machine 備份。[他的筆記在此。](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/)登入後馬上出現一波 `mdworker`，單憑這一點並不能證明索引壞掉了。

## Docker 會讓 Mac 變慢嗎？

會，當它的虛擬機器正在執行時。Docker Desktop 在 Mac 上會在 Linux 虛擬機器中執行容器。[它的設定](https://docs.docker.com/desktop/settings-and-maintenance/settings/)將該虛擬機器的預設值設為這台 Mac 記憶體的一半。活動監視器接著會為整個 guest 顯示一個行程。你看不到裡面的資料庫是獨立一列。

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/)預設開啟。沒有任何容器執行一段時間後（除非你已更改，否則為 5 分鐘），Docker 會停止該虛擬機器。Docker 表示這能將主機 CPU 與記憶體用量減少 2 GB 以上。Docker 狀態圖示上若有月亮圖示，表示虛擬機器已停止。啟動容器的指令會喚醒它，第一個指令約需 3 至 10 秒。

如果 Resource Saver 已關閉，或容器仍在執行，虛擬機器會保持運作，無論你有沒有看著 Docker，Mac 都會花掉那份記憶體。工作完成時請結束 Docker Desktop。那才是提速的做法。刪除 Docker 的磁碟映像檔是另一件具破壞性的事：[Docker 的 Mac 常見問題](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)指出，降低磁碟映像檔的最大大小會刪除該映像檔，連同裡面的每個容器與映像。其他工具也會回報那個檔案的最大大小，而不是它實際使用的空間。那些儲存數字如何不一致，見[為什麼你刪除檔案後 Mac 儲存空間仍顯示已滿](/zh-tw/articles/why-mac-storage-numbers-disagree/)。

## 清理 Mac 會讓它變快嗎？

只有在磁碟太滿時才會。清理能還回磁碟空間，前提是那些檔案是真正的快取、舊記錄檔，或是可以重新下載的安裝檔。只有在前述情況下，也就是啟動磁碟太滿無法正常運作時，它才會還回速度。一台磁碟還空一半、但記憶體圖表為紅色的 Mac，不會因為清理工具刪掉了 `~/Library/Caches` 就變快。它只會讓那些被刪快取的應用程式下次啟動更慢。

找出表格中哪一列符合你面前的這台 Mac。只變動那一件事。重複同一個任務。如果什麼都沒變，表示那一列不是正確的原因。

## 來源

- Apple，[如果你的 Mac 執行緩慢](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)。
- Apple，[在活動監視器中查看記憶體用量](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac)。Swap、快取檔案與記憶體壓力圖表。
- Apple，[檢查你的 Mac 是否需要更多 RAM](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)。綠色、黃色與紅色，以及「僅有空閒記憶體並不代表 Mac 會更快」的說明。
- Apple，[釋放 Mac 上的儲存空間](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。
- Apple，[登入項目與擴充功能](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)。
- Apple，[登入時自動開啟項目](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)。按住 Shift 略過登入項目。
- Apple，[關於 Spotlight 索引建立](https://support.apple.com/en-us/102321)。2026 年 8 月 25 日更新。
- Howard Oakley，[在背景：Spotlight 索引建立](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/)，2026 年 2 月 10 日。
- Docker 文件，[變更你的 Docker Desktop 設定](https://docs.docker.com/desktop/settings-and-maintenance/settings/)。記憶體上限預設為主機記憶體的一半。
- Docker 文件，[Resource Saver 模式](https://docs.docker.com/desktop/use-desktop/resource-saver/)。
- Docker 文件，[Docker Desktop for Mac 常見問題](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。磁碟映像檔，以及降低其最大大小會刪除什麼。
