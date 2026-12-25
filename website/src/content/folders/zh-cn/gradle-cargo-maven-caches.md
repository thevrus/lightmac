---
title: "可以删除 ~/.gradle、~/.cargo 和 ~/.m2 吗？各自装着什么"
description: 大多可以。Gradle、Cargo 和 Maven 的下载缓存会在下次构建时重建，但 ~/.cargo/bin 里有你安装的工具。这里说明每个文件夹是什么。
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: 里面的缓存可以。不要删 ~/.cargo/bin，也不要删配置文件，如 ~/.m2/settings.xml 或 Gradle 初始化脚本。
comesBack: 依赖会在下次构建时重新下载，所以删除后的第一次构建会变慢，并且需要网络。
lightmac: 应用的清理会处理 Gradle、Maven 和 Cargo 缓存，近期用过的也包括在内。共享的 CARGO_TARGET_DIR 永远由你决定。
---

大多可以。`~/.gradle`、`~/.cargo` 和 `~/.m2` 各有一个下载缓存，构建工具会在下次构建时把它重新填满。它们各自也装着不是缓存的东西：Cargo 的 `bin` 文件夹里有你安装的程序，Maven 的 `settings.xml` 和 Gradle 初始化脚本是配置。删缓存文件夹，不要删整个目录。

## ~/.gradle 里有什么？

这是 Gradle 用户主目录，[Gradle 文档](https://docs.gradle.org/current/userguide/directory_layout.html)表示 `GRADLE_USER_HOME` 可以移动它。它包含：

| 文件夹 | 是什么 |
| --- | --- |
| `caches` | 已下载的依赖和其他缓存 |
| `wrapper/dists` | 项目包装器下载的 Gradle 版本 |
| `jdks` | 为工具链下载的 JDK |
| `daemon` | 守护进程注册表和日志 |
| `init.d` | 你的全局初始化脚本。保留它。 |
| `gradle.properties` | 你的全局设置，通常包含凭据。保留它。 |

Gradle 本身会清理。根据其文档，未使用的已发布包装器版本保留 30 天，快照版本保留 7 天，依赖缓存会丢弃超过 30 天未使用的构件。清理在守护进程停止时于后台运行，最多每 24 小时一次。你可以在 `init.d` 下的初始化脚本中更改保留期，例如 `cache-settings.init.gradle.kts`，使用 `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)` 这类设置，而 `cleanup = Cleanup.DISABLED` 会关闭它。Gradle 表示缓存清理只能通过初始化脚本配置。手动清空之后，用 `--offline` 运行的构建如果模块未缓存，就会失败。

## ~/.cargo 里有什么？

Cargo 的[主文件夹](https://doc.rust-lang.org/cargo/guide/cargo-home.html)包含：

| 文件夹 | 是什么 |
| --- | --- |
| `bin` | 用 `cargo install` 或 `rustup` 安装的程序。不是缓存。 |
| `config.toml`、`credentials.toml` | 你的 Cargo 设置和注册表令牌。保留它们。 |
| `registry/index` | 注册表中各 crate 的元数据 |
| `registry/cache` | 已下载的 `.crate` 归档文件 |
| `registry/src` | 那些归档文件解包后的内容 |
| `git/db`、`git/checkouts` | Git 依赖 |

Cargo 手册表示，从原理上你能移除缓存的任何部分，而 Cargo 会通过解包归档、检出仓库或重新下载来恢复源代码。Cargo 也会自行清理。它跟踪全局缓存的使用情况，删除 3 个月未使用过的已下载文件，以及 1 个月后无需网络即可再生的文件。默认情况下该检查最多每天运行一次，`cache.auto-clean-frequency`（或 `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`）可以更改它。离线时它不会运行。项目的 `target` 文件夹中的构建输出不在跟踪之列：`cargo clean` 会移除它，`cargo clean -n` 会显示它将删除什么。

## ~/.m2 里有什么？

Maven 的本地仓库默认是 `~/.m2/repository`，见 [`localRepository`](https://maven.apache.org/settings.html)的文档。Maven 表示它会缓存远程下载，并保存你在本地构建、尚未发布的构件。它的指南说你不必管理它，“除非磁盘空间不足时就清理它”。问题在于后半句。你用 `mvn install` 构建、从未发布的构件只存在于那里，所以删除文件夹前先看。旁边还有 `~/.m2/settings.xml` 和 `settings-security.xml`，保存你的设置和加密密码；它们不属于仓库，应保留。

想更窄地清理，依赖插件的 [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) 目标能从本地仓库移除当前项目的依赖：

```
mvn dependency:purge-local-repository -DreResolve=false
```

默认情况下它在删除后重新解析它们，`-DreResolve=false` 关闭这一步。项目之外，`-DmanualInclude=group:artifact` 之意是指明删除什么。

## 如何先检查大小？

这些只会读取：

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

然后 `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` 显示可以删除的部分。我们测量的那台 Mac 上这三个文件夹都不存在，所以我们没有可引用的大小。

## LightMac 对这些缓存的处理

应用的清理会处理 `~/.gradle/caches`、`native`、`wrapper/dists` 和 `jdks`、Maven 的 `~/.m2/repository` 和 `wrapper/dists`，以及 Cargo 的 `registry`（缓存、源、索引）和 `git`，近期用过的也包括在内。`clm` 命令要等它们闲置 3 天。例外是装有你自己本地构建的 `~/.m2/repository`（见下文）。超过 7 天的 Gradle 守护进程日志算作垃圾。多项目共享的 `CARGO_TARGET_DIR` 永远由你决定。它从不碰 `~/.cargo/bin`。移除的一切进入废纸篓，撤销可以放回去。见[LightMac 清理的内容](/zh-cn/safety/)。

Maven 尚未发布的本地构建是这类文件夹里唯一无法靠下载替代的东西。如果 `~/.m2/repository` 中有任何由 `mvn install` 或 `publishToMavenLocal` 放入的内容，LightMac 会把整个文件夹列为需复核，且从不勾选它。如果里面只有下载内容，它就和其他缓存一样处理。相关：[npm、pnpm 和 Yarn 缓存](/zh-cn/folders/npm-pnpm-yarn-caches/)和[Homebrew 缓存](/zh-cn/folders/homebrew-cache/)。每一种的等待时间见[Mac 上的开发者文件：哪些可以删除，哪些会恢复](/zh-cn/articles/what-developer-files-on-a-mac-come-back/)。

## 来源

- Gradle，[Gradle 用户主目录](https://docs.gradle.org/current/userguide/directory_layout.html)和[依赖缓存](https://docs.gradle.org/current/userguide/dependency_caching.html)。布局、保留默认值、初始化脚本设置、`--offline`。
- Cargo，[Cargo 主目录](https://doc.rust-lang.org/cargo/guide/cargo-home.html)、[配置：缓存](https://doc.rust-lang.org/cargo/reference/config.html)和[cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html)。文件夹、自动清理时长和频率。
- Maven，[仓库简介](https://maven.apache.org/guides/introduction/introduction-to-repositories.html)、[设置](https://maven.apache.org/settings.html)和[dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html)。
