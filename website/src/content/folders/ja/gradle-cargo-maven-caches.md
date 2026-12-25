---
title: "~/.gradle、~/.cargo、~/.m2 を削除できますか？各フォルダの中身"
description: 概ねはい。Gradle、Cargo、Maven のダウンロードキャッシュは次のビルドで再構築されますが、`~/.cargo/bin` にはインストールしたツールが入っています。各フォルダの中身を示します。
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: 中のキャッシュははい。`~/.cargo/bin` はいけませんし、`~/.m2/settings.xml` や Gradle init スクリプトなどの設定ファイルもいけません。
comesBack: 依存関係は次のビルドで再ダウンロードされるため、直後の初回ビルドは遅くなり、ネットワークが必要です。
lightmac: アプリの Clean は Gradle、Maven、Cargo のキャッシュを最近使ったものも含めて取ります。共有された CARGO_TARGET_DIR は常にユーザーの判断です。
---

概ねはい。`~/.gradle`、`~/.cargo`、`~/.m2` にはそれぞれ、ビルドツールが次のビルドで再充填するダウンロードキャッシュが入っています。それぞれにキャッシュではないものも入っています。Cargo の `bin` フォルダにはインストールしたプログラムがあり、Maven の `settings.xml` と Gradle の init スクリプトは設定です。ディレクトリ全体ではなく、キャッシュフォルダを削除します。

## ~/.gradle の中身は何ですか？

これは Gradle ユーザーホームで、[Gradle ドキュメント](https://docs.gradle.org/current/userguide/directory_layout.html)によれば `GRADLE_USER_HOME` で移動できます。入っているものは次のとおりです。

| フォルダ | 内容 |
| --- | --- |
| `caches` | ダウンロードした依存関係とその他のキャッシュ |
| `wrapper/dists` | プロジェクトラッパーがダウンロードした Gradle バージョン |
| `jdks` | ツールチェーン用にダウンロードした JDK |
| `daemon` | デーモンレジストリとログ |
| `init.d` | グローバル init スクリプト。保持する。 |
| `gradle.properties` | グローバル設定。資格情報を含むことも多い。保持する。 |

Gradle 自体も片付けを行います。そのドキュメントによれば、未使用のリリース済みラッパーバージョンは 30 日間、スナップショットバージョンは 7 日間保持され、依存関係キャッシュは 30 日より長く未使用のアーティファクトを落とします。片付けはデーモン停止時にバックグラウンドで実行され、最大で 24 時間に 1 回です。保持期間は `init.d` 配下の init スクリプト（例えば `cache-settings.init.gradle.kts`）で変更でき、`releasedWrappers.setRemoveUnusedEntriesAfterDays(...)` のような設定や、`cleanup = Cleanup.DISABLED` でオフにできます。Gradle によれば、キャッシュクリーニングは init スクリプトでのみ設定できます。手動で消した後に `--offline` でビルドを実行すると、モジュールがキャッシュされていない場合に失敗します。

## ~/.cargo の中身は何ですか？

Cargo の[ホームフォルダ](https://doc.rust-lang.org/cargo/guide/cargo-home.html)には次が入っています。

| フォルダ | 内容 |
| --- | --- |
| `bin` | `cargo install` または `rustup` でインストールしたプログラム。キャッシュではない。 |
| `config.toml`、`credentials.toml` | Cargo 設定とレジストリトークン。保持する。 |
| `registry/index` | レジストリ内のクレートのメタデータ |
| `registry/cache` | ダウンロードした `.crate` アーカイブ |
| `registry/src` | 展開されたそれらのアーカイブ |
| `git/db`、`git/checkouts` | Git 依存関係 |

Cargo ブックによれば、理論上キャッシュの任意の部分を削除でき、Cargo はアーカイブの展開、リポジトリのチェックアウト、再ダウンロードでソースを復元します。Cargo 自体も自動で片付けます。グローバルキャッシュの使用を追跡し、3 か月間未使用のダウンロードファイルと、1 か月後にネットワークなしで再生成できるファイルを削除します。そのチェックは既定で最大で 1 日に 1 回実行され、`cache.auto-clean-frequency`（または `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`）で変更できます。オフラインでは実行されません。プロジェクトの `target` フォルダにあるビルド出力は追跡されません。`cargo clean` で削除され、`cargo clean -n` で削除されるものが分かります。

## ~/.m2 の中身は何ですか？

Maven のローカルリポジトリは既定で `~/.m2/repository` で、[`localRepository`](https://maven.apache.org/settings.html)に文書化されています。Maven はリモートダウンロードをキャッシュし、ローカルでビルドしてまだリリースしていないアーティファクトを保持すると述べています。そのガイドには、管理する必要はない、とあります。「ディスク領域が不足したら消す場合を除く」という留保付きです。引っかかるのは後半です。`mvn install` でビルドして公開しなかったアーティファクトはそこにしか存在しないため、フォルダを削除する前に確認します。隣には `~/.m2/settings.xml` と `settings-security.xml` があり、設定と暗号化パスワードが入っています。リポジトリの一部ではなく、残すべきものです。

より狭い消去には、依存関係プラグインの[`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html)ゴールで現在のプロジェクトの依存関係をローカルリポジトリから削除します。

```
mvn dependency:purge-local-repository -DreResolve=false
```

既定では削除後に再解決を行い、`-DreResolve=false` でそれがオフになります。プロジェクト外では `-DmanualInclude=group:artifact` で削除するものを名指しします。

## 先にサイズを確認するにはどうしますか？

これらは読み取りのみです。

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

次に `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` で、消える部分が分かります。測定した Mac にはこれらのフォルダのいずれも存在しなかったため、引用するサイズはありません。

## LightMac がこれらのキャッシュで行うこと

アプリの Clean は `~/.gradle/caches`、`native`、`wrapper/dists`、`jdks`、Maven の `~/.m2/repository` と `wrapper/dists`、Cargo の `registry`（cache、src、index）と `git` を、最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。例外は、自分のローカルビルドが入った `~/.m2/repository` です（下記参照）。7 日より古い Gradle デーモンログはジャンクとして数えます。プロジェクト間で共有された `CARGO_TARGET_DIR` は常にユーザーの判断です。`~/.cargo/bin` には決して触れません。削除したものはすべてゴミ箱へ移動し、Undo で戻します。[LightMac がクリーニングするもの](/ja/safety/)を参照してください。

Maven の未リリースのローカルビルドは、これらのフォルダの中でダウンロードでは置き換えられない唯一のものです。`~/.m2/repository` に `mvn install` や `publishToMavenLocal` で置かれたものが一つでもあれば、LightMac はフォルダ全体を review にし、チェックを入れることはありません。ダウンロードしたものだけなら、他のキャッシュと同じ扱いです。関連：[npm、pnpm、Yarn キャッシュ](/ja/folders/npm-pnpm-yarn-caches/)と[Homebrew キャッシュ](/ja/folders/homebrew-cache/)。それぞれの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Gradle、[Gradle User Home ディレクトリ](https://docs.gradle.org/current/userguide/directory_layout.html) と [依存関係キャッシング](https://docs.gradle.org/current/userguide/dependency_caching.html)。レイアウト、保持の既定値、init スクリプト設定、`--offline`。
- Cargo、[Cargo Home](https://doc.rust-lang.org/cargo/guide/cargo-home.html)、[設定：cache](https://doc.rust-lang.org/cargo/reference/config.html) と [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html)。フォルダ、自動クリーニングの年数と頻度。
- Maven、[リポジトリ入門](https://maven.apache.org/guides/introduction/introduction-to-repositories.html)、[設定](https://maven.apache.org/settings.html) と [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html)。
