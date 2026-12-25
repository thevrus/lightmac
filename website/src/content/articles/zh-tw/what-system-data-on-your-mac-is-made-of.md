---
title: 你 Mac 上的系統資料是什麼，以及如何縮小它
description: 系統資料是 Mac 上的一列剩餘項目，不是你可以清空的資料夾。以下是其中實際裝著什麼的地圖，以及哪一部分你可以動。
date: 2026-12-10
updated: 2026-12-11
---

系統資料是那一列剩餘項目，你要一個資料夾一個資料夾地縮小它。[Apple 表示你無法把那個類別當成一個類別來管理。](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac)它存放記錄檔、快取、虛擬記憶體檔案、字型、外掛程式與應用程式支援。它的大小會隨 Mac 的狀態而改變。你要處理的是裡面真正的資料夾。一款一次勾選整列的清理工具，不表示它知道自己指的是哪個檔案。

## Mac 上的系統資料是什麼？

[Apple 的儲存空間文章](https://support.apple.com/en-us/102624)稱系統資料（有時標示為「其他」），是由不符合應用程式、文稿、照片或其他具名欄位的 Apple 與第三方檔案所使用的空間。這個類別是一種測量。它不是 Finder 中一個同名資料夾。

LightMac 的「我的 Mac」畫面「系統資料是什麼？」會測量下方這些資料夾在這台 Mac 上的情況。它什麼都不移除。一鍵清理仍只會拿取垃圾、冷門與閒置項目，每一項都有路徑。

| 什麼落入了這一列 | 誰該動它 | 細節在哪裡 |
| --- | --- | --- |
| 快取與記錄檔 | 你，在知道應用程式會重建它們之後 | 見下方，以及建置資料夾的開發者頁面 |
| 垃圾桶、可清除空間、本機快照 | 大多是 macOS。你自己清空垃圾桶 | [為什麼你刪除檔案後 Mac 儲存空間仍顯示已滿](/zh-tw/articles/why-mac-storage-numbers-disagree/) |
| iPhone 與 iPad 備份 | 你，從 Finder 的備份清單動，不要依資料夾名稱 | 見下方 |
| Docker、Xcode、模擬器、套件資料夾 | 你，在知道什麼會回來的前提下 | [Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/) |
| 你已移除應用程式的支援檔案 | 你，依 bundle id 配對 | [刪除 Mac 應用程式之後還剩下什麼](/zh-tw/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`、swap、其他使用者的家目錄 | 留著別碰 | 見下方 |

## 刪除快取與記錄檔安全嗎？

`~/Library/Caches` 與 `~/Library/Logs` 可以。Application Support 不行。`~/Library/Caches` 與 `~/Library/Logs` 是這一列的尋常內容。應用程式本應能在失去快取之後繼續運作。下次啟動會在它重建時比較慢。那筆交易是以磁碟空間換一段等待，而且不會讓 Mac 變快。Mac 變慢與磁碟已滿是不同問題的時機，見[為什麼我的 Mac 這麼慢？](/zh-tw/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

Application Support 被歸入同一列含糊的欄位中，但它不是快取。其中的資料庫可能是你的郵件、聊天或圖庫的唯一副本。那些要留著。清單見[Mac 清理工具絕對不能刪的東西](/zh-tw/articles/what-a-mac-cleaner-must-never-delete/)。

## 快照、垃圾桶，以及既空閒又已用的空間

有三種東西會讓這一列膨脹，但它們不是一堆可以拖出去的垃圾。

垃圾桶中的檔案在你清空之前仍算已用。本機 Time Machine 快照會被算作可用儲存空間，而 Apple 會在它們過期時，或當某樣東西需要空間時刪除它們。可清除空間可以同時顯示為已用與可用。相同的位元組，兩個答案。

以上都無法靠刪除名為系統資料的資料夾來解決，因為根本沒有這種資料夾。分開的數字，以及 Apple 自己放棄本機快照的方法，見[為什麼你刪除檔案後 Mac 儲存空間仍顯示已滿](/zh-tw/articles/why-mac-storage-numbers-disagree/)。

## 如何刪除 Mac 上舊的 iPhone 備份？

Finder 將備份存放在 `~/Library/Application Support/MobileSync/Backup/`。[Apple 的頁面](https://support.apple.com/en-us/108809)（2026 年 10 月 20 日更新）告訴你從「前往」>「前往檔案夾」開啟那個資料夾。每份備份是一個以長識別碼命名的目錄，不是手機的名稱。這就是為什麼你不要在 Finder 中挑一個就丟掉。

連接裝置，在 Finder 邊欄中選取它，開啟「一般」，按一下「管理備份」。清單會顯示裝置與日期。刪除，或如果你想保留那份備份不被取代，就封存它。Apple 表示，被刪除的備份無法復原。刪除它不會移除手機本身的任何東西。

一支你已不再擁有的手機的備份，而其資料已存活在你現在用的手機上，就是正佔用這一列卻毫無用處的那一份。你仍在使用之手機的最新備份是該保留的那一份，除非 iCloud 已經有一份最新副本。

## Docker、Xcode，以及你已移除的應用程式

DerivedData、裝置符號、模擬器執行階段、`node_modules` 與 Docker 的磁碟映像檔，體積大到足以主宰開發者 Mac 上的系統資料。它們不是同一種檔案。有些會在下次編譯時重建。封存檔、Docker 磁碟區與沒有鎖定檔的專案不會。那個分界見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

支援檔案、登入輔助程式與一筆 Homebrew 記錄，可能在應用程式本身進入垃圾桶後仍停留在這裡。請依 bundle id 配對它們，並留著另一個已安裝應用程式仍在使用的資料夾。那項檢查見[刪除 Mac 應用程式之後還剩下什麼](/zh-tw/articles/what-remains-after-you-delete-a-mac-app/)。

## 你該留著別碰的東西

`/System` 是 macOS。Swap 與睡眠映像檔是 Apple 列入此類別的虛擬記憶體檔案。它們存在，是因為這台 Mac 正在運作。移除它們不是清理，提供它們的清理工具找錯了目標。

其他使用者的家目錄是他們的檔案。你刻意安裝的字型是你的。一個你仍在使用之應用程式在啟動時載入的外掛程式，屬於那個應用程式，即使儲存空間長條圖將它歸入系統資料。

## 為什麼 macOS 更新後系統資料變大？

人們回報系統資料在更新後馬上跳增，例如 Apple 社群討論串中的[升級 Tahoe 26.2 後多了 700 GB](https://discussions.apple.com/thread/256239409)與[150 GB](https://discussions.apple.com/thread/256265577)。Apple 記錄了在那個時刻發生的兩件事。Time Machine 在 macOS 更新前[會建立一份本機快照](https://support.apple.com/en-us/102154)，而它會停留在磁碟上，直到 Time Machine 將它移除。Spotlight 在軟體更新後[會再次建立索引](https://support.apple.com/en-us/102321)，資料量大時可能要花幾個小時或幾天。Apple 並未表示其中任何一項可以解釋那麼大的跳增。

讓這台 Mac 接上電源放一天，再讀一次長條圖。如果它仍然很大，`tmutil listlocalsnapshots /` 會顯示快照是否在那裡。它只讀不寫。Apple 放棄快照的步驟見[為什麼你刪除檔案後 Mac 儲存空間仍顯示已滿](/zh-tw/articles/why-mac-storage-numbers-disagree/)。

## 為什麼什麼都沒刪數字卻會變？

Apple 表示這個類別會隨這台 Mac 目前的狀態而變化。重新啟動會丟掉暫存檔案。[以安全模式啟動](https://support.apple.com/en-us/102624)會清掉一些系統快取，而那些快取會在你工作時再次建立。快照會自行老化而消失。長條圖可以在沒有任何清理工具介入的情況下縮小，也可能在同一天因為應用程式重建了快取或 Time Machine 又建立了一份快照而再次變大。

如果數字很大，開啟與表格相符的那一列。只變動那一件事。等它有時間重新計算後，再讀一次長條圖。重新計算不會立即完成，將「系統資料」再作一次單一按鈕處理，也不會讓它變快。

## 來源

- Apple，[在 Mac 上變更儲存空間設定](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac)。系統資料無法當成一個類別管理。它包含記錄檔、快取、虛擬記憶體檔案、字型、應用程式支援與外掛程式，且會隨 Mac 的狀態而改變。
- Apple，[釋放 Mac 上的儲存空間](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。系統資料（或「其他」）是所有不屬於更具體類別的內容。安全模式會清掉一些系統快取。
- Apple，[關於 Time Machine 本機快照](https://support.apple.com/en-us/102154)。2026 年 7 月 6 日更新。macOS 更新前會建立一份快照。
- Apple，[關於 Spotlight 索引建立](https://support.apple.com/en-us/102321)。2026 年 8 月 25 日更新。軟體更新後索引會再次執行。
- Apple 社群，[升級 Tahoe 26.2 後系統資料 700 GB](https://discussions.apple.com/thread/256239409)與[如何修復系統資料佔用 150 GB？](https://discussions.apple.com/thread/256265577)。個別回報，不是調查。
- Apple，[尋找與管理你的 iPhone、iPad 與 iPod touch 備份](https://support.apple.com/en-us/108809)。2026 年 10 月 20 日更新。MobileSync 路徑，以及從 Finder 刪除備份。被刪除的備份無法復原。
