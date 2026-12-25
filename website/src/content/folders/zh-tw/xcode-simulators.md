---
title: "可以刪除 Xcode 模擬器嗎？裝置與執行階段，安全區分"
description: 可以，但同一個名稱下藏著兩種不同的東西。裝置存放你的測試應用程式與資料。執行階段是大型作業系統映像，Xcode 可以再次下載它們。
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: 大多可以。執行階段是一次可重新取得的下載。裝置存放你放上去的應用程式與資料，那些不會回來。
comesBack: 執行階段會從 Xcode 再次下載。已刪除的裝置可以再次建立，但會是空的。其應用程式與資料已消失。
lightmac: 一鍵清理只會移除執行階段已被移除、因此無法啟動的模擬器。每個其他模擬器都等你處理。
measured: 在我們其中一台 Mac 上，CoreSimulator/Devices 在 2 個執行階段（iOS 26.5 與 iOS 27.0）上的 6 台模擬器共佔 23 GB；最大模擬器為 6.07 GB，最小為 2.35 GB（Xcode 27.3，2026 年 12 月）
---

可以刪除模擬器，但「模擬器」指的是兩件事，它們行為不同。執行階段是作業系統映像，當你要求時 Xcode 都會再次下載它。裝置是一台有其自己應用程式與資料的模擬手機。刪除一個裝置更接近抹除一支手機，而不是清除快取。

## 模擬器裝置與執行階段有什麼不同？

執行階段就是 iOS（或 watchOS、tvOS、visionOS）系統本身。裝置是一個機型，例如 iPhone，設定為在某個執行階段上執行。

| | 裝置 | 執行階段 |
| --- | --- | --- |
| 它是什麼 | 一台模擬手機，連同其應用程式、設定與檔案 | 裝置開機用的作業系統映像 |
| 位置 | `~/Library/Developer/CoreSimulator/Devices`，每個裝置一個資料夾 | 由 Xcode 管理，不在那個資料夾內 |
| 刪除後遺失什麼 | 你的測試應用程式與其資料 | 執行階段內沒有任何東西被遺失。建在其上的裝置在你重新安裝它之前會停止開機，LightMac 的「清理」接著會移除它們 |
| 用什麼移除 | 裝置中心，或 `simctl delete` | Xcode >「設定」>「元件」，或 `simctl runtime delete` |

在我們其中一台 Mac 上，Devices 資料夾在 2 個執行階段上的 6 台模擬器共佔 23 GB。最大模擬器為 6.07 GB，最小為 2.35 GB。`xcrun simctl runtime list` 將兩個執行階段顯示為獨立的磁碟映像，因此那 23 GB 並不包含它們。

## 如何刪除未使用的執行階段？

在 Xcode 中，選擇 Xcode >「設定」，按一下「元件」。[Apple 文件](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)指出，Xcode 會顯示每個已安裝元件連同可回收的儲存空間。在「其他已安裝平台」下，按一下執行階段旁的資訊按鈕，再按一下「刪除」。若要取回一個，請使用「取得」按鈕，或以「加上平台」取得舊版發布。

在 Terminal 中，請先列出。列出只讀不寫：

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` 顯示刪除選項：指定某個執行階段、`--notUsedSinceDays <days>`、`--unusable` 或 `--outdated`。它也有 `--dry-run`，會印出將被刪除的內容且不刪除任何東西。請先執行那個。

## simctl delete unavailable 做什麼？

它會刪除目前 Xcode 無法執行的模擬器裝置。`xcrun simctl help delete` 將它描述為刪除「目前 Xcode SDK 不支援的裝置」。移除執行階段後，建在其上的裝置會留下且無法開機，這個指令可清除它們。

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

第一個指令會顯示哪些裝置被標示為不可用。同一說明文字還列出另外兩種形式。`unused-default` 會移除從未使用的預設裝置，`all` 會移除每個裝置。以這種方式刪除的裝置就消失了。其應用程式與資料不會回來。

## 刪除模擬器裝置安全嗎？

對你的 Mac 與原始碼來說安全。裝置裡沒有任何原始碼。你會失去你在此上面設定好的一切：一支已登入的測試帳戶、手工填好的資料庫、種子應用程式狀態。如果你會用指令碼重建那些，刪除的代價是零。若不會，請保留該裝置。

你隨時可以建立新的。裝置中心（Apple 在[管理你的模擬與實體裝置](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)中有文件）會為任何已安裝執行階段建立一個模擬器，或以 `xcrun simctl create <name> <device type> [<runtime>]` 做同樣的事。新裝置從空的開始。

不要手動把 CoreSimulator 資料夾拖到垃圾桶。Xcode 與 `simctl` 會維護一份裝置清單，在它們背後移除資料夾會留下指向不存在位置的項目。

## LightMac 如何處理模擬器

LightMac 將模擬器裝置視為冷門項目，其一鍵清理僅在該裝置的執行階段已被移除、因而無法啟動時才會移除它。每個其他裝置都等你選擇，因為它可能存放著你想要的應用程式與資料。LightMac 移除的裝置會進入垃圾桶，復原會將它放回。

較小的模擬器檔案就是普通快取。每個裝置的 `data/tmp` 資料夾與 `~/Library/Logs/CoreSimulator` 是垃圾。`CoreSimulator/Caches`、`~/Library/Developer/XCPGDevices` 中的 playground 模擬器，以及 `~/Library/Developer/Xcode/UserData/Previews` 中的 SwiftUI 預覽模擬器，都是快取，應用程式的清理會移除它們，最近用過的也包括在內。`clm` 指令會等它們未使用滿 3 天。該執行階段的模擬器下次開機時，會重建其快取。完整清單見[LightMac 清理的內容](/zh-tw/safety/)。

相鄰的 Xcode 資料夾遵循不同規則。[DerivedData](/zh-tw/folders/xcode-deriveddata/)是下次建置時回來的建置輸出，[裝置支援](/zh-tw/folders/xcode-device-support/)會在搭載該作業系統版本的裝置連線時回來。每項的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Apple，[下載並安裝額外的 Xcode 元件](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)。元件設定、可回收儲存數字，以及刪除執行階段。
- Apple，[在裝置中心管理你的模擬與實體裝置](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)。新增與移除模擬器。
- `xcrun simctl help delete`、`xcrun simctl runtime help` 與 `xcrun simctl help create`，在 macOS 上以 Xcode 27.3 執行。引用於上方的刪除與執行階段選項。
