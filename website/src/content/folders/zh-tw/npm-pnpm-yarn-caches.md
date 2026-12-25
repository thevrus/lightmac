---
title: "可以刪除 npm、pnpm 與 Yarn 快取嗎？路徑與指令"
description: 可以。npm、pnpm 與 Yarn 快取只存放下載，因此下次安裝會再次取得它們。以下是路徑、正確指令，以及 _npx 為何不同。
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: 下載快取可以。下次安裝會再次取得。~/.npm/_npx 不同，因為 npx 會從其中執行工具。
comesBack: 下次安裝時的一次下載，因此你使用的每個套件都需要連網一次。
lightmac: 應用程式的清理會移除 npm、pnpm 與 Yarn 下載快取，最近用過的也包括在內。npx 工具與 Yarn Berry 全域快取等你處理。
measured: 在我們其中一台 Mac 上，~/.npm/_cacache 為 65 MB，pnpm 儲存庫為 13 GB（v3 5.3 GB、v10 148 MB、v11 7.7 GB）（2026 年 12 月）
---

可以刪除 npm、pnpm 與 Yarn 快取。它們存放管理器已下載的套件，因此最壞的結果是你下次安裝時的一次下載。你的專案、它們的 `node_modules` 資料夾與鎖定檔不在其中。同一區域中唯一不是普通快取的資料夾是 `~/.npm/_npx`，見下方說明。

## 每個套件管理器將快取放在哪裡？

| 管理器 | macOS 上的預設路徑 | 詢問工具 |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

npm 的[文件](https://docs.npmjs.com/cli/v11/commands/npm-cache)指出，在 POSIX 系統上快取位於 `~/.npm`，資料在名為 `_cacache` 的資料夾中。pnpm 的[儲存庫設定](https://pnpm.io/settings/store)預設在 macOS 上為 `~/Library/pnpm/store`，除非已設定 `$PNPM_HOME` 或 `$XDG_DATA_HOME`。若你的路徑不同，那些變數或 `storeDir` 設定就是原因。請如表格所示詢問工具，不要假設。

## 如何清除 npm 快取？

請執行 `npm cache clean --force`。npm 文件稱清除「通常不必要」，因為快取可自行修復，損壞的資料會被刪除並再次取得。需要 `--force` 旗標，是因為快取只應為了回收磁碟空間而清除。

若要改為檢查它，請執行 `npm cache verify`。它在離線時運作，會移除不再需要的資料，並檢查其餘內容的完整性。在我們其中一台 Mac 上，`~/.npm/_cacache` 存放了 65 MB，因此對許多人來說這是小的那一個。

## 如何清除 pnpm 儲存庫？

請執行 `pnpm store prune`。它會移除系統上沒有任何專案使用的套件。pnpm 的[儲存庫文件](https://pnpm.io/cli/store)指出，清理對你的專案沒有副作用，被移除的套件會在需要時再次下載。它也指出，pnpm 在更新後會保留舊版本，因此未使用的套件會在你清理（prune）之前累積起來。

pnpm 會透過[硬連結](https://pnpm.io/symlinked-node-modules-structure)將 `node_modules` 中的每個檔案都連結到儲存庫中的同一份副本，以節省磁碟。這有兩個後果。一個專案的 `node_modules` 本身只多佔很少的空間。而且任何專案仍連結著的套件並非未使用，因此 prune 會留著它。

在我們其中一台 Mac 上，儲存庫為 13 GB，分在三個以儲存庫版本命名的資料夾中：v3 為 5.3 GB、v10 為 148 MB、v11 為 7.7 GB。`pnpm store path` 會印出你目前的 pnpm 使用的那一個。我們沒有找到說明舊版資料夾的 pnpm 文件，因此請將其他兩個視為要檢查的殘留項目，而不是已被 prune 證明安全的項目。它們和其他一樣是下載資料，但確實的做法是先執行 `pnpm store path`，再看旁邊還有什麼。

## 如何清除 Yarn 快取？

在 Yarn classic 中，`yarn cache clean` [會清除全域快取](https://classic.yarnpkg.com/en/docs/cli/cache)，下一次 `yarn install` 會再次填滿它。`yarn cache dir` 會印出其位置，`yarn cache list` 會列出其中的套件。你也可以給模組名稱，只清除那些模組。

在 Yarn Berry 中，該指令行為不同。[其預設](https://yarnpkg.com/cli/cache/clean)會移除專案專屬快取，`--mirror` 會改為移除全域鏡像，`--all` 會移除兩者。在預設的 `enableGlobalCache: true` 下，Yarn 會將[快取檔案存放在其全域資料夾中](https://yarnpkg.com/configuration/yarnrc)，而非專案中，`globalFolder` 設定其位置。清理後請執行 `yarn install`。

## 為什麼 ~/.npm/_npx 不同？

它不是同種意義上的下載快取。`npx` 會在那裡安裝工具，並從該資料夾執行它。以 `npx` 啟動的 MCP 伺服器就是一個範例。若你在其中一個執行時刪除資料夾，那個工具會失去其模組。npm 有自己的指令對付它：`npm cache npx ls` 列出項目，`npm cache npx rm` 移除部分或全部，`npm cache npx info` 顯示其中一個。請先結束使用它的工具。

## LightMac 如何處理這些快取

npm 快取（`~/.npm/_cacache` 與 `_prebuilds`）、pnpm 儲存庫及其主資料快取、pnpm `dlx` 安裝，以及 Yarn classic 快取，都是下載快取，應用程式的清理會移除它們，最近用過的也包括在內。`clm` 指令會等它們未使用滿 3 天。`~/.npm/_npx` 與 Yarn Berry 全域快取（`~/.yarn/berry/cache`）標示為待檢視，因此會等你處理。LightMac 移除的一切都會進入垃圾桶，復原會將它放回。清單見[LightMac 清理的內容](/zh-tw/safety/)。

相關頁面：這些快取所供養的專案資料夾在[node_modules 頁面](/zh-tw/folders/node-modules/)中，其他套件快取在[Homebrew 快取](/zh-tw/folders/homebrew-cache/)與[Gradle、Cargo 與 Maven](/zh-tw/folders/gradle-cargo-maven-caches/)中。每一項的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- npm，[npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache)。位置、`clean --force`、`verify`、`npx` 子指令、自行修復。
- pnpm，[pnpm store](https://pnpm.io/cli/store)與[儲存庫設定](https://pnpm.io/settings/store)。`store path`、`store prune`、預設 `storeDir`。
- pnpm，[符號連結 node_modules 結構](https://pnpm.io/symlinked-node-modules-structure)。指向儲存庫的硬連結。
- Yarn classic，[yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache)。`dir`、`list`、`clean`。
- Yarn，[yarn cache clean](https://yarnpkg.com/cli/cache/clean)與[.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc)。`--mirror`、`--all`、`enableGlobalCache`、`globalFolder`。
- 本機查核：`npm cache --help`、`du -sh`。
