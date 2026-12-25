---
title: 除了 Apple 之外，還有哪些項目會隨你的 Mac 一起啟動
description: 登入後第一分鐘很慢，通常是你在要求它開啟的應用程式還在開啟。以下說明如何分辨登入項目與殘留項目，以及 LightMac 不會關閉什麼。
date: 2026-12-10
updated: 2026-12-11
---

一台 Mac 登入後第一分鐘很慢，之後就沒事了，通常是因為它還在開啟你要求它開啟的項目。Apple 維護兩份清單：登入時開啟的項目，以及允許在關閉時工作的應用程式。第三組，啟動代理程式與守護程式，從不出現在這兩份清單上。其中有些是你已刪除之應用程式的殘留項目。

## 如何查看 Mac 登入時開啟什麼？

開啟系統設定、一般、[登入項目與擴充功能](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)。

「登入時開啟」是你在登入時開啟的應用程式、文件、資料夾與伺服器。選取一項即可移除它。「App 背景活動」是應用程式在未開啟時工作的開關，例如檢查更新或同步。這是兩項不同的工作。一個應用程式可以不在「登入時開啟」清單中，仍在背景執行。

若要一次查看沒有任何這些項目的 Mac，[按住 Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)並按一下「登入」，或者如果你從未看到登入視窗，就在開機進度條期間全程按住 Shift。桌面出現時放開 Shift。這次登入會略過清單，但不會改變它。若這次登入很快，下次又慢，清單就是原因。Mac 變慢其餘部分（當磁碟不是問題時），見[為什麼我的 Mac 這麼慢？](/zh-tw/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)。

## 為什麼已刪除的應用程式還在登入時啟動？

刪除一個應用程式，不一定會刪掉它註冊的輔助程式。輔助程式是一個小型 plist。你自己的放在 `~/Library/LaunchAgents`。適用於每位使用者的放在 `/Library/LaunchAgents`。以系統身分隨機器啟動的，放在 `/Library/LaunchDaemons`。

殘留項目的情況是：那個 plist 指向的程式已不存在，它所在的應用程式也未安裝。它仍可能被要求啟動，但無法完成工作。那些是第一批該關閉的項目，接著隨那個應用程式的其餘部分一同移除。該應用程式的其他檔案如何熬過垃圾桶，見[刪除 Mac 應用程式之後還剩下什麼](/zh-tw/articles/what-remains-after-you-delete-a-mac-app/)。

有些 plist 在停止時會再次啟動（`KeepAlive`），或依計時器啟動，或在檔案變更時啟動。這些比在登入時執行一次就退出的項目成本更高。記錄會說明是哪一種。在你斷定該項目閒置之前，請先讀它。

## LightMac 列出什麼，什麼留給系統設定

「我的 Mac」內的「隨你的 Mac 一起啟動」，會讀取上述三個資料夾，並略過任何 Apple 自己的內容。`/System/Library` 永遠不會被讀取。清單依應用程式分組，殘留項目在前。每一列會說明它是什麼、何時執行，以及記錄的路徑。

它不會關閉任何東西，也不會刪除 plist。那個單一按鈕會開啟系統設定中的登入項目，因為 macOS 允許你更改清單的地方就是那裡。

macOS 自己的登入項目清單在讀取時要求管理員密碼。LightMac 永遠不會索取那個密碼，因此該清單會標示為未讀取，你要改用系統設定。權限封閉的記錄也會被點名，並原封不動留著。

## 哪些項目不要關閉

Apple 自己的項目不在 LightMac 的清單上，也不該拿來實驗。一個你仍在使用的應用程式的輔助程式，且其工作你認得出來（例如同步、你每天開啟的選單列工具），就該留著。關閉一個你不認得的項目，登出再登入，看看你是否想念它。接著下一個。一次翻動一堆開關，會讓你無法分辨是哪一個是這台 Mac 需要的。

如果程式本身已經消失，關閉該項目並不會刪除 plist。移除那個檔案該屬於那個已解除安裝應用程式的其餘處理，而且會進入垃圾桶，而不是直接離開磁碟。

## 來源

- Apple，[登入項目與擴充功能](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)。登入時開啟與 App 背景活動。
- Apple，[登入時自動開啟項目](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)。按住 Shift 略過只適用於一次登入。
