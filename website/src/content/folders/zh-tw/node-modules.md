---
title: "可以刪除舊專案的 node_modules 嗎？先檢查鎖定檔"
description: 可以，如果專案有鎖定檔。npm ci 或你的套件管理器會再次安裝同一棵樹。沒有鎖定檔，就沒有東西能確切還原它。
date: 2026-12-18
path: <project>/node_modules
safe: 鎖定檔放在旁邊時可以。沒有鎖定檔時，相同版本無法還原，因此留著。
comesBack: 下次安裝時，從鎖定檔回來。除非套件管理器的快取中有套件，否則需要網路。
lightmac: 列在自己的畫面上。一鍵清理只有在專案中沒有任何檔案在 90 天內有變更、沒有任何東西開著該專案，且鎖定檔能重建它時才會移除。
---

可以刪除一個你已經一陣子沒碰過的專案中的 `node_modules`，只要鎖定檔放在旁邊。該資料夾存放某個專案已安裝的相依性。鎖定檔記錄了確切是哪些版本。`package.json` 與鎖定檔都有時，一次安裝會重建同一棵樹。沒有鎖定檔，就無法重建。

## 刪除 node_modules 安全嗎？

專案有 `package-lock.json`、`npm-shrinkwrap.json`、`pnpm-lock.yaml` 或 `yarn.lock` 時是安全的。你的原始碼不在 `node_modules` 中。請先檢查三件事：

1. 鎖定檔存在，且位於專案資料夾中，不只是上層資料夾中。
2. 你沒有編輯過 `node_modules` 內的檔案。在那裡手動做的修補會遺失。
3. 鎖定檔沒有未提交的變更。如果有，下次安裝可能與你要刪除的樹不一致。

## 如何取回 node_modules？

使用 npm 時，請執行 `npm ci`。其[文件](https://docs.npmjs.com/cli/v11/commands/npm-ci)指出，它需要既有的 `package-lock.json` 或 `npm-shrinkwrap.json`，會移除已存在的 `node_modules`，若鎖定檔與 `package.json` 不一致，便以錯誤退出，而不是改寫鎖定檔。pnpm 與 Yarn 會讀取它們自己的鎖定檔，並以同樣方式從中安裝。

套件會在快取中時從管理器的下載快取而來，不在快取中時從網路而來。如果你也清掉了那個快取，第一次安裝就是完整下載。兩個資料夾都在[npm、pnpm 與 Yarn 快取頁面](/zh-tw/folders/npm-pnpm-yarn-caches/)中。

## 如何找到我 Mac 上的 node_modules 資料夾？

這條指令只讀不寫。它列出目錄下每個 `node_modules` 資料夾，而不進入其中：

```
find ~/Developer -name node_modules -type d -prune
```

將 `~/Developer` 換成你的專案所在位置。若要查看大小，將清單送入 `du`：

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

用這種方式掃描整個家目錄很慢。從你存放程式碼的資料夾開始。

## 為什麼許多 node_modules 資料夾加起來不到它們的大小？

使用 pnpm 時，`node_modules` 中的檔案都是指向儲存庫（store）中同一份副本的硬連結。pnpm 的[文件](https://pnpm.io/symlinked-node-modules-structure)指出，`node_modules` 內每個套件的每個檔案，都是指向內容定址儲存庫的硬連結，符號連結只用於建構相依性圖。兩個有相同套件的專案共用磁碟區塊。因此刪除一個 pnpm 專案的 `node_modules` 釋放很少，而清單中的數字加總可能超過你實際拿回的量。

npm 與 Yarn classic 會複製檔案，因此每個專案的資料夾各佔自己的空間。這就是為什麼舊的 npm 專案是大的那一種。

| 情況 | 可以刪除嗎？ | 什麼會回來 |
| --- | --- | --- |
| 有鎖定檔，無本機編輯 | 可以 | 相同版本，下次安裝時 |
| 沒有鎖定檔 | 留著 | 新安裝可能挑到更新版本 |
| 鎖定檔有未提交變更 | 先查看 | 編輯後的鎖定檔所記載的內容 |
| pnpm 專案 | 釋放很少 | 指向儲存庫的連結，幾秒內回來 |

## LightMac 如何處理 node_modules

LightMac 將相依性資料夾列在自己的畫面上，並有自己的按鈕。一鍵清理只有在以下全部成立時才會移除專案的資料夾：專案中沒有任何檔案在 90 天內有變更、沒有任何東西開著該專案（編輯器、終端機、正在執行的 `node`）、鎖定檔能重建它們，且裡面沒有你的任何東西。沒有鎖定檔的專案永遠不會被提供，其鎖定檔有未提交變更的專案會留給你處理。移除相依性永遠不會碰你的原始碼。LightMac 移除的內容會進入垃圾桶，復原會將它放回。見[LightMac 清理的內容](/zh-tw/safety/)。

套件管理器自己的快取是分開的，且分開清理：[npm、pnpm 與 Yarn 快取](/zh-tw/folders/npm-pnpm-yarn-caches/)。另一個在你工作時會填滿的快取是[Homebrew 的](/zh-tw/folders/homebrew-cache/)。每一項的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- npm，[npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci)。需要鎖定檔，移除既有的 `node_modules`，不一致時報錯。
- pnpm，[符號連結 node_modules 結構](https://pnpm.io/symlinked-node-modules-structure)。檔案是指向儲存庫的硬連結。
