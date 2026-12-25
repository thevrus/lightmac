---
title: "可以刪除 Xcode 封存檔嗎？為什麼 Apple 說要保留已出貨的建置"
description: 只有在該建置不在 App Store 或 TestFlight 上時才可以。Apple 表示要保留你發行的每個建置的封存檔，因為崩潰報告需要它的 dSYM。
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: 僅限你從未出貨過的建置。Apple 表示要保留你發行的每個建置的封存檔。
comesBack: 不會。封存檔是你只做過一次的建置。稍後重建相同原始碼不會得到相同的 dSYM。
lightmac: 僅供檢視，永不一鍵處理。LightMac 會列出封存檔，也會列出專案內的 .xcarchive 檔案，供你決定。
---

只有在你從未出貨過那個建置時才可以。`~/Library/Developer/Xcode/Archives` 存放你以「產品」>「封存」建立的封存檔，而 Apple 在 Xcode 文件中的指示很直接：「你必須保留你發行的應用程式每個建置的 Xcode 封存檔。」與大多數開發者資料夾不同，沒有任何東西會再次建立封存檔。

## Xcode 封存檔裡面是什麼？

封存檔是你應用程式的一個建置，連同其除錯資訊，以 `.xcarchive` 套件形式儲存。Apple 的[建立應用程式封存檔](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)指出，當你發行時，Xcode 會依照你挑選的方法重新包裝封存檔的內容。封存時，[Xcode 會收集你應用程式的全部二進位檔與 `dSYM` 檔案](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)並存入其中。

你可以在封存檔管理員中看到它們：「視窗」>「封存檔管理員」，挑你的應用程式，按一下「產品」下的「封存檔」。檔案位於上述路徑下，Finder 也會顯示它們。

## 為什麼 Apple 說要保留封存檔？

為了崩潰報告。一個二進位檔與其 `dSYM` 檔案由建置 UUID 綁在一起，唯有 UUID 相同時兩者才相容。以不同的 Xcode 版本或不同的建置設定再次建置相同原始碼，UUID 就不相同。Apple 的頁面表示要保留「你發行的特定建置的 `dSYM` 檔案」。

沒有相符的 dSYM，崩潰報告就只是一串十六進位位址。當正確的 dSYM 檔案在 Mac 上時，Xcode 會為崩潰報告加上符號名稱。Apple 也表示，沒有封存檔，「你可能無法從崩潰報告診斷問題」。

## 哪些封存檔可以安全刪除？

| 封存檔 | 可以安全刪除嗎？ |
| --- | --- |
| 你從未上傳或匯出過的建置 | 通常可以 |
| 在 TestFlight 或 App Store 上的建置 | 保留，除非你已將其 dSYM 存放在別處 |
| 每個已出貨版本中的最新建置 | 保留 |
| 來自再也沒有人能執行的版本的建置 | 由你決定 |

如果你上傳建置時連同符號一起上傳，App Store Connect 可以為它送到「崩潰」管理員的崩潰報告加上符號名稱。你也可以在封存檔管理員中選取一個封存檔，並下載除錯符號放入其中，依[Apple 的 Xcode 說明](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)，這在你仍持有的封存檔缺少符號時會有幫助。

丟棄封存檔前，請先以一個 dSYM 對照一個二進位檔：

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

UUID 相符表示這兩者屬於同一對。

## 刪除封存檔能釋放很多空間嗎？

視應用程式而定。每個封存檔都帶著一份完整建置與其符號，因此資料夾會隨你出的每個版本成長。決定前先查看，因為那條指令只讀不寫：

```
du -sh ~/Library/Developer/Xcode/Archives
```

我們測量的 Mac 上沒有封存檔資料夾，因此本頁不給大小數字。

## LightMac 如何處理封存檔

LightMac 永遠不會在一鍵中拿走封存檔。封存檔位於待檢視等級：列出來讓你看見，且僅在你選擇時才移除。那涵蓋 `~/Library/Developer/Xcode/Archives` 與專案內的任何 `.xcarchive`。你移除的任何東西都會進入垃圾桶，復原會將它放回；但從垃圾桶清空的封存檔不會回來。「清理」可能拿走的內容列在[LightMac 清理的內容](/zh-tw/safety/)中。

其他 Xcode 資料夾清除起來更安全。[DerivedData](/zh-tw/folders/xcode-deriveddata/)會在下次編譯時重建，[裝置支援](/zh-tw/folders/xcode-device-support/)會在裝置連線時再次複製。每項等待多久見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Apple，[建置應用程式以包含除錯資訊](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。建置 UUID、保留 dSYM 檔案，以及保留每個已發行封存檔的指示。
- Apple，[建立應用程式封存檔](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)。封存檔是什麼，以及封存檔管理員。
- Apple，[使用崩潰報告與裝置記錄診斷問題](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs)。發行前保留封存檔。
- Apple，[下載除錯符號](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)。Xcode 將 dSYM 檔案放入選取的封存檔。
