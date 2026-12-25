---
title: "可以刪除 ~/.gradle、~/.cargo 與 ~/.m2 嗎？每個裡面裝著什麼"
description: 大多可以。Gradle、Cargo 與 Maven 的下載快取會在下次建置時重建，但 ~/.cargo/bin 存放你安裝的工具。以下是每個資料夾是什麼。
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: 裡面的快取可以。~/.cargo/bin 不行，~/.m2/settings.xml 或 Gradle 初始化指令碼之類的設定檔也不行。
comesBack: 相依性會在下次建置時再次下載，因此之後第一次建置會比較慢，而且需要網路。
lightmac: 應用程式的清理會移除 Gradle、Maven 與 Cargo 快取，最近用過的也包括在內。共用的 CARGO_TARGET_DIR 永遠由你決定。
---

大多可以。`~/.gradle`、`~/.cargo` 與 `~/.m2` 各自存放一份下載快取，建置工具會在下次建置時再次填滿。每一者也存放了不是快取的東西：Cargo 的 `bin` 資料夾有你安裝的程式，Maven 的 `settings.xml` 與 Gradle 的初始化指令碼是設定。請刪除快取資料夾，不要刪整個目錄。

## ~/.gradle 裡面是什麼？

這是 Gradle 的使用者主目錄，而 [Gradle 文件](https://docs.gradle.org/current/userguide/directory_layout.html)指出 `GRADLE_USER_HOME` 可以移動它。裡面有：

| 資料夾 | 它是什麼 |
| --- | --- |
| `caches` | 已下載的相依性與其他快取 |
| `wrapper/dists` | 專案包裝器（wrapper）下載的 Gradle 版本 |
| `jdks` | 為工具鏈下載的 JDK |
| `daemon` | Daemon 註冊表與記錄檔 |
| `init.d` | 你的全域初始化指令碼。請保留。 |
| `gradle.properties` | 你的全域設定，通常帶有憑證。請保留。 |

Gradle 本身就會清理。依其文件，未使用的已發布 wrapper 版本會保留 30 天，快照版本保留 7 天，相依性快取會丟棄超過 30 天未使用的產物。清理會在 daemon 停止時於背景執行，最多每 24 小時一次。你可以在 `init.d` 下的初始化指令碼中更改保留時間，例如 `cache-settings.init.gradle.kts`，使用 `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)` 這類設定，而 `cleanup = Cleanup.DISABLED` 可將它關閉。Gradle 表示快取清理只能透過初始化指令碼設定。手動清除之後，若模組未被快取，以 `--offline` 執行的建置會失敗。

## ~/.cargo 裡面是什麼？

Cargo 的[主資料夾](https://doc.rust-lang.org/cargo/guide/cargo-home.html)存放：

| 資料夾 | 它是什麼 |
| --- | --- |
| `bin` | 用 `cargo install` 或 `rustup` 安裝的程式。不是快取。 |
| `config.toml`、`credentials.toml` | 你的 Cargo 設定與註冊表權杖。請保留。 |
| `registry/index` | 註冊表中各 crate 的中繼資料 |
| `registry/cache` | 已下載的 `.crate` 檔案 |
| `registry/src` | 上述檔案，解包後 |
| `git/db`、`git/checkouts` | Git 相依性 |

Cargo 手冊指出，理論上你可以移除快取的任何部分，Cargo 會透過解包檔案、檢出倉庫或重新下載來還原原始碼。Cargo 也會自行清理。它會追蹤全域快取的使用情況，刪除 3 個月未使用的已下載檔案，以及 1 個月後可不經網路再生的檔案。那項檢查預設最多每天執行一次，`cache.auto-clean-frequency`（或 `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`）可以更改它。它不會在離線時執行。專案 `target` 資料夾中的建置輸出不在追蹤之列：`cargo clean` 會移除它，`cargo clean -n` 會顯示那會刪除什麼。

## ~/.m2 裡面是什麼？

Maven 的本機倉庫預設為 `~/.m2/repository`，如 [`localRepository`](https://maven.apache.org/settings.html)所記錄。Maven 表示它會快取遠端下載，並存放你在本機建置、尚未發布的產物。其指南指出，你不需要管理它，「除非磁碟空間不足，那就清理」。陷阱在第二部分。你用 `mvn install` 建置、從未發布的產物，只存在於那裡，因此刪除資料夾前請先看。旁邊的 `~/.m2/settings.xml` 與 `settings-security.xml` 存放你的設定與加密密碼；它們不是倉庫的一部分，應該留著。

若要範圍更窄的清除，相依性外掛的 [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html)目標會從本機倉庫移除目前專案的相依性：

```
mvn dependency:purge-local-repository -DreResolve=false
```

預設它在刪除後會重新解析，`-DreResolve=false` 可關閉該行為。在專案之外，`-DmanualInclude=group:artifact` 會指出要移除什麼。

## 如何先查看大小？

以下只讀不寫：

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

接著 `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` 會顯示可以移除的部分。我們測量的 Mac 上這幾個資料夾都不存在，因此沒有可引用的大小數字。

## LightMac 如何處理這些快取

應用程式的清理會移除 `~/.gradle/caches`、`native`、`wrapper/dists` 與 `jdks`、Maven 的 `~/.m2/repository` 與 `wrapper/dists`，以及 Cargo 的 `registry`（cache、src、index）與 `git`，最近用過的也包括在內。`clm` 指令會等它們未使用滿 3 天。例外是存有你自己本機建置的 `~/.m2/repository`（見下文）。超過 7 天的 Gradle daemon 記錄檔算作垃圾。專案之間共用的 `CARGO_TARGET_DIR` 永遠由你決定。它永遠不會碰 `~/.cargo/bin`。移除的一切都會進入垃圾桶，復原會將它放回。見[LightMac 清理的內容](/zh-tw/safety/)。

Maven 尚未發布的本機建置是這些資料夾中唯一無法用下載取代的東西。如果 `~/.m2/repository` 裡有任何由 `mvn install` 或 `publishToMavenLocal` 放入的內容，LightMac 會將整個資料夾列為待檢視，而且永遠不會勾選它。如果裡面只有下載內容，就和其他快取一樣處理。相關頁面：[npm、pnpm 與 Yarn 快取](/zh-tw/folders/npm-pnpm-yarn-caches/)與[Homebrew 快取](/zh-tw/folders/homebrew-cache/)。每一項的等待時間見[Mac 上的開發者檔案：可以刪除什麼，以及什麼會回來](/zh-tw/articles/what-developer-files-on-a-mac-come-back/)。

## 來源

- Gradle，[Gradle 使用者主目錄](https://docs.gradle.org/current/userguide/directory_layout.html)與[相依性快取](https://docs.gradle.org/current/userguide/dependency_caching.html)。版面、保留預設值、初始化指令碼設定、`--offline`。
- Cargo，[Cargo 主目錄](https://doc.rust-lang.org/cargo/guide/cargo-home.html)、[設定：快取](https://doc.rust-lang.org/cargo/reference/config.html)與[cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html)。資料夾、自動清理年限與頻率。
- Maven，[倉庫入門](https://maven.apache.org/guides/introduction/introduction-to-repositories.html)、[設定](https://maven.apache.org/settings.html)與[dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html)。
