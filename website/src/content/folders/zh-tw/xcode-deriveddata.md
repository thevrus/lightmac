---
title: "可以刪除 Xcode DerivedData 嗎？它裝著什麼，代價是什麼"
description: 可以。~/Library/Developer/Xcode/DerivedData 是建置輸出。刪除它每個專案要付一次完整建置與一份新索引的代價，裡面沒有你的任何東西。
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: 可以。它存放建置輸出、索引與記錄檔。你的原始碼、Git 歷史與封存檔不在裡面。
comesBack: 舊的建置與測試記錄檔之外的一切。每個專案的下一次建置都是完整建置，索引從頭開始。
lightmac: 應用程式的清理會移除 DerivedData，Xcode 關閉時也包括最近的資料夾。已刪除專案的資料夾立即移除。
measured: 預設資料夾中為 1.6 MB，同一種輸出在一個 Swift 套件內為 1.4 GB（2026 年 12 月）
---

可以刪除 Xcode DerivedData。`~/Library/Developer/Xcode/DerivedData` 是 Xcode 存放建置成果的地方：編譯後的產品、程式碼索引、建置記錄檔與 Swift 套件檢出。裡面都不是原始碼。刪除它，每個專案的下一次建置都要從零開始。這就是全部成本。

## DerivedData 裡面是什麼？

每個專案一個資料夾，以專案名稱加上雜湊命名，例如 `MyApp-abcdefghijklmnop`。每一個裡面有：

| 資料夾 | 它存放什麼 |
| --- | --- |
| `Build` | 編譯後的應用程式、框架與中間目標檔 |
| `Index.noindex` | 程式碼補全、跳到定義與搜尋背後的索引 |
| `Logs` | 建置、測試與執行記錄，也就是 Xcode 報告導覽器中的那些 |
| `SourcePackages` | 已檢出的 Swift 套件與已下載的二進位產物 |

專案資料夾旁邊是共用快取，例如 `ModuleCache.noindex` 與 `CompilationCache.noindex`。所有專案都使用它們，下次建置會再次填滿。

## 刪除 DerivedData 安全嗎？

安全。舊的建置與測試記錄檔之外，那裡沒有東西會遺失：建置會全部再寫一次。如果你要在 Finder 中清除它，請先結束 Xcode。否則 Xcode 可能正寫入你剛移除的資料夾。

Xcode 27 新增了「刪除 Derived Data」選單項目，可清除目前開啟專案的資料夾。在 [WWDC26 Xcode 實驗室](https://developer.apple.com/videos/play/wwdc2026/8013/)中，Xcode 團隊給了使用它的兩個好理由：磁碟空間用盡，或建置卡住。他們也表示，清除它來修復失敗通常是繞過某個錯誤的做法，而一再出現的失敗值得一份錯誤回報。

## 如何刪除 DerivedData？

有三種方式，從最窄到最寬：

1. 在 Xcode 27 中，對開啟的專案使用「刪除 Derived Data」。
2. 若要查看資料夾，請前往 Xcode >「設定」>「位置」，按一下 Derived Data 路徑旁的箭頭。
3. 若要全部清除，請結束 Xcode 並執行：

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

那條指令會略過垃圾桶。在 Finder 中將資料夾拖到垃圾桶可以做同樣的事，並且可以復原。

## 為什麼我的 DerivedData 資料夾幾乎是空的？

在我們其中一台 Mac 上，預設資料夾只有 1.6 MB，就只是兩個共用快取。建置輸出在別處。一個在 Terminal 中建置的 Swift 套件將 1.4 GB 放進它自己的 `.build/out` 資料夾，版面如同 DerivedData，裡面有 `Intermediates.noindex`、`Products` 與 `ModuleCache.noindex`。`swift build --help` 點出了原因：預設建置引擎現在是 Swift Build，也就是 Xcode 使用的同一個引擎，它會寫入套件的 `.build` 資料夾。傳入 `xcodebuild -derivedDataPath <folder>` 的建置指令碼也會刻意做同樣的事。

清除 `~/Library/Developer/Xcode/DerivedData` 不會碰到那些資料夾。在你斷定建置快取很小之前，請先在專案中尋找 `.build` 資料夾，以及名為 `DerivedData` 的資料夾。

## 刪除 DerivedData 會讓 Xcode 變快嗎？

單靠它不會。之後第一次建置會比較慢，因為沒有任何快取。之後的建置恢復平常速度。清除它可能修復的是一種壞掉的狀態：過期的索引結果、非得從頭開始才不失敗的建置，或拒絕更新的預覽。如果那不是你的問題，唯一收益就是磁碟空間。

## LightMac 如何處理 DerivedData

LightMac 會讀取每個 DerivedData 資料夾屬於哪個專案。當專案已不在磁碟上時，沒有任何東西會再重建那個資料夾，因此它會立即進入一鍵清理。當專案仍存在時，只要 Xcode 開著，應用程式的清理就不會動最近用過的資料夾。Xcode 關閉時，它可能移除近期專案的資料夾，下一次建置會是完整建置。`clm` 指令會等該資料夾未使用滿 3 天。LightMac 移除的一切都會進入垃圾桶，復原會將它放回。它可能清理的完整清單見[LightMac 清理的內容](/zh-tw/safety/)。

其他大型 Xcode 資料夾的處理方式不同。[模擬器](/zh-tw/folders/xcode-simulators/)存放你放上去的應用程式與資料。[裝置支援](/zh-tw/folders/xcode-device-support/)只有在你再次插入該裝置時才會回來，[封存檔](/zh-tw/folders/xcode-archives/)永遠不會回來。刪除每個開發者資料夾後要等多久，見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Apple，[Xcode 秘訣與技巧團體實驗室](https://developer.apple.com/videos/play/wwdc2026/8013/)，WWDC26 第 8013 場。「刪除 Derived Data」選單，以及 Xcode 團隊認為你應該何時使用它。
- Apple，`xcodebuild(1)` 手冊頁（在 Terminal 中執行 `man xcodebuild`）。`-derivedDataPath` 設定衍生資料（derived data）的資料夾。
- Swift，[Swift Build](https://github.com/swiftlang/swift-build)，Xcode 背後的建置引擎，也是 `swift build` 的預設引擎。已於 Swift 6.4 上以 `swift build --help` 確認。
