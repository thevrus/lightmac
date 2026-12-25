---
title: "可以刪除 Xcode iOS DeviceSupport 嗎？它裝著什麼，什麼會回來"
description: 可以。DeviceSupport 資料夾是你插入過裝置的符號副本。下次那個作業系統版本連線時，Xcode 會慢慢地再次複製它們。
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: 可以。它存放你連接過的裝置的符號檔案，不是你的專案或封存檔。
comesBack: 會，在下一個搭載該作業系統版本的裝置連線時，再次從裝置複製。之後第一次連線會比較慢。
lightmac: 一鍵清理會保留每個平台最新的作業系統版本，舊版本在未使用 60 天後移除。
---

可以刪除 `~/Library/Developer/Xcode/iOS DeviceSupport`。它是各個你已連接到 Xcode 之裝置的作業系統的除錯符號快取。裡面沒有你的任何東西。如果再次連接搭載那個作業系統版本的裝置，符號會再次複製，而且第一次連線會很慢。

Apple 沒有記錄這個資料夾，因此本頁只說明這個資料夾的用途與 LightMac 觀察到的情況。它不承諾內部細節。

## iOS DeviceSupport 裡面是什麼？

每個你連接過之裝置的作業系統版本一個資料夾，外加其他平台的同層資料夾。每一個都存放該作業系統的符號，Xcode 在你於裝置上除錯應用程式時使用它們。你的應用程式會呼叫不在你專案中的系統程式碼，而那些符號描述了它們。

| 資料夾 | 平台 |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone 與 iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | 你在其上除錯的其他 Mac |

你不會在每台 Mac 上都看到全部四個。資料夾只在你連接過該平台裝置時存在。在我們其中一台 Mac 上，它們一個都不存在，因為從未插入任何實體裝置。

## 刪除 DeviceSupport 安全嗎？

安全。這些檔案是副本，裝置才是原品。如果某個作業系統版本很舊、而你沒有執行它的裝置，你可能再也不需要那個資料夾。如果需要，Xcode 會再次取得它。通常的代價是 Xcode 準備裝置以供除錯時的一次等待。

手動清除資料夾前請先結束 Xcode。如此可避免 Xcode 寫入你正在移除的資料夾。

## 能拿回多少空間？

它有你連接過的每個作業系統版本各一個資料夾，因此一部經歷多次發布更新的手機可能留下好幾個。決定前先查看你的有多大：

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

那條指令只讀不寫。已無裝置對應的版本資料夾，是值得移除的那些。最新版本是你下次連線最可能需要的那一個。

## LightMac 如何處理 DeviceSupport

LightMac 會保留每個平台資料夾中最新的作業系統版本，並原封不動留著。舊版本在未使用 60 天後進入一鍵清理。它們的符號快取在 3 天後進入。移除的一切都會進入垃圾桶，復原會將它放回。

這條規則保留了你大概會用到的資料夾，並清掉你已經用過的版本。「清理」可能拿走的清單見[LightMac 清理的內容](/zh-tw/safety/)。

## DeviceSupport 與模擬器或封存檔相同嗎？

不相同。DeviceSupport 用於實體裝置。[模擬器](/zh-tw/folders/xcode-simulators/)是另一個資料夾，模擬器裝置存放的是不會回來的應用程式與資料。[封存檔](/zh-tw/folders/xcode-archives/)是你已出貨的建置，Apple 告訴你要保留它們。三者之中，只有 DeviceSupport 會自行回來。

每個開發者資料夾需要多久回來，見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Apple，[建置應用程式以包含除錯資訊](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。除錯符號是什麼，以及除錯為何需要它們。
- Apple，[在裝置中心管理你的模擬與實體裝置](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)。實體裝置與 Xcode 配對。
- Apple 沒有為 DeviceSupport 資料夾本身發布頁面。資料夾名稱與各平台同層資料夾來自檢查我們自己的 Mac 與 LightMac 的規則。
