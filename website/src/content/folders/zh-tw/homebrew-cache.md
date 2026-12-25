---
title: "可以刪除 Homebrew 快取嗎？brew cleanup 與它存放的位置"
description: 可以。~/Library/Caches/Homebrew 只存放下載。執行 brew cleanup，加上 --prune=all 可清空，先用 -n 看會移除什麼。
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: 可以。它存放已下載的 bottle、cask 與中繼資料。已安裝的軟體存放在別處。
comesBack: 一次下載，下次你重新安裝或升級那個檔案已被移除的套件時。
lightmac: 應用程式的清理會移除 Homebrew 下載（downloads 與 Cask），最近用過的也包括在內。
measured: 在我們其中一台 Mac 上，~/Library/Caches/Homebrew 為 2.7 GB，其中 downloads 佔 2.3 GB（2026 年 12 月）
---

可以刪除 Homebrew 快取。`~/Library/Caches/Homebrew` 存放 Homebrew 已下載的檔案，因此移除它們只會在你之後重新安裝該套件時付出一次下載的成本。你安裝的 formulae 與 casks 位於 Homebrew 的前綴目錄中，不在這個資料夾裡。清除它最安全的方式是 Homebrew 自己的 `brew cleanup`。

## Homebrew 快取在哪裡？

詢問 Homebrew：

```
brew --cache
```

在 macOS 上預設為 `~/Library/Caches/Homebrew`。[Homebrew 手冊頁](https://docs.brew.sh/Manpage)指出 `$HOMEBREW_CACHE` 用於設定它（「以此目錄作為下載快取」），因此回覆不同就表示該變數已設定。在我們其中一台 Mac 上，該資料夾為 2.7 GB，其中 2.3 GB 在 `downloads` 中。

## brew cleanup 會移除什麼？

依 `brew help cleanup`，它會移除所有 formulae 與 casks 的過期鎖定檔與已過時的下載，以及已安裝 formulae 的舊版本。加上名稱之後，它只對那些套件做這些事。它也會移除超過 120 天的下載。你可以用 `$HOMEBREW_CLEANUP_MAX_AGE_DAYS` 更改該上限。

普通的 `brew cleanup` 是刻意保守的。最近的下載，或你目前安裝版本的下載，可以留著。

## 如何釋放最多空間？

依此順序使用這些選項：

| 指令 | 它做什麼 |
| --- | --- |
| `brew cleanup -n` | 模擬執行。顯示將被移除的內容，不移除任何東西。 |
| `brew cleanup` | 上述的標準清理。 |
| `brew cleanup --prune=all` | 移除所有快取檔案。`--prune=<days>` 移除超過指定天數的檔案。 |
| `brew cleanup -s` | 清除快取，包括最新版本的下載。已安裝 formulae 與 casks 的下載仍會保留。 |
| `brew cleanup --prune-prefix` | 只清理前綴目錄中的符號連結與目錄，不移除其他檔案。 |

請先執行 `brew cleanup -n`。`-n` 是 `--dry-run` 的縮寫，是此處唯一不會讓你付出任何代價的指令。

如果你想要整個資料夾消失，同樣的說明文字給出了 `rm -rf "$(brew --cache)"`。那會略過垃圾桶，而上述普通指令可以用較低風險達成同樣的效果。

## Homebrew 會自行清理嗎？

部分會。在 `brew install`、`brew upgrade` 與 `brew reinstall` 之後，Homebrew 會為它碰過的套件執行清理，除非已設定 `$HOMEBREW_NO_INSTALL_CLEANUP`。完整清理也會在 `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS` 所定的天數之後執行，該值預設為 30。因為那些執行與安裝、升級綁在一起，一台很少使用 `brew` 的 Mac 會把舊下載留很久。這就是快取如何達到幾 GB 的原因。

## 如果我刪掉它再重新安裝會怎樣？

什麼都不會壞。Homebrew 會再次下載 bottle 或 cask 檔案。你付出的是下載時間。

## LightMac 如何處理 Homebrew 快取

LightMac 將 `~/Library/Caches/Homebrew/downloads` 與 `Cask` 資料夾當作可再次取得的下載，應用程式的清理會移除它們，最近用過的也包括在內。`clm` 指令會等它們未使用滿 3 天。它移除的一切都會進入垃圾桶，復原會將它放回。清理永遠不會執行 `brew install`、`uninstall` 或 `upgrade`。它可能清理的內容見[LightMac 清理的內容](/zh-tw/safety/)。

其他套件快取有各自的頁面：[npm、pnpm 與 Yarn](/zh-tw/folders/npm-pnpm-yarn-caches/)與[Gradle、Cargo 與 Maven](/zh-tw/folders/gradle-cargo-maven-caches/)。每一項的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Homebrew，[手冊頁](https://docs.brew.sh/Manpage)。`brew cleanup` 選項、`brew --cache`、`HOMEBREW_CACHE`、`HOMEBREW_CLEANUP_MAX_AGE_DAYS`、`HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`、`HOMEBREW_NO_INSTALL_CLEANUP`。
- 本機查核：`brew help cleanup`、`brew --cache`、`du -sh`。
