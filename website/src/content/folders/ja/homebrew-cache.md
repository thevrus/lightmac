---
title: "Homebrew キャッシュを削除できますか？brew cleanup と場所"
description: はい。~/Library/Caches/Homebrew にはダウンロードのみが入っています。brew cleanup を実行し、--prune=all で空にし、最初に -n で削除対象を確認します。
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: はい。ダウンロードした bottle、cask、メタデータが入っています。インストール済みソフトウェアは別の場所にあります。
comesBack: ファイルを削除したパッケージを次に再インストールまたはアップグレードするときのダウンロード。
lightmac: アプリの Clean は Homebrew のダウンロード（downloads と Cask）を最近使ったものも含めて取ります。
measured: 当社の 1 台の Mac で 2026 年 12 月に ~/Library/Caches/Homebrew が 2.7 GB、そのうち downloads が 2.3 GB
---

はい、Homebrew キャッシュを削除できます。`~/Library/Caches/Homebrew` には Homebrew がダウンロードしたファイルが入っているため、それらを削除すると、後でそのパッケージを再インストールする場合にダウンロードのコストがかかります。インストール済みの formulae と casks はこのフォルダではなく Homebrew のプレフィックスにあります。それを消す最も安全な方法は、Homebrew 自身の `brew cleanup` です。

## Homebrew キャッシュはどこにありますか？

Homebrew に聞きます。

```
brew --cache
```

macOS では既定は `~/Library/Caches/Homebrew` です。[Homebrew manpage](https://docs.brew.sh/Manpage)によれば `$HOMEBREW_CACHE` がそれを設定します（「このディレクトリをダウンロードキャッシュとして使う」）。そのため異なる答えはその変数が設定されていることを意味します。当社の 1 台の Mac でそのフォルダは 2.7 GB で、そのうち 2.3 GB は `downloads` にありました。

## brew cleanup は何を削除しますか？

`brew help cleanup` によれば、すべての formulae と casks の古いロックファイルと古いダウンロード、およびインストール済み formulae の旧バージョンを削除します。名前を付けると、そのパッケージにのみ行います。120 日より古いダウンロードも削除します。その上限は `$HOMEBREW_CLEANUP_MAX_AGE_DAYS` で変更できます。

通常の `brew cleanup` は意図的に慎重です。最近のダウンロードや、インストール済みバージョン向けのダウンロードは残ることがあります。

## 最も領域を空けるにはどうしますか？

この順番でオプションを使います。

| コマンド | 役割 |
| --- | --- |
| `brew cleanup -n` | ドライラン。削除されるものを示し、何も削除しない。 |
| `brew cleanup` | 上記の標準クリーニング。 |
| `brew cleanup --prune=all` | すべてのキャッシュファイルを削除する。`--prune=<days>` はその日数より古いものを削除する。 |
| `brew cleanup -s` | 最新バージョン向けのダウンロードも含めキャッシュをスクラブする。インストール済み formulae と casks 向けのダウンロードは引き続き保持される。 |
| `brew cleanup --prune-prefix` | プレフィックスからシンボリックリンクとディレクトリだけを prune し、他のファイルは削除しない。 |

先に `brew cleanup -n` を実行します。`-n` は `--dry-run` の略で、ここでコストのかからない唯一のコマンドです。

フォルダ自体を完全に消したい場合は、同じヘルプ文に `rm -rf "$(brew --cache)"` が示されています。ゴミ箱をスキップします。上記の通常コマンドのほうがリスク少なく同じ作業を行います。

## Homebrew は自ら片付けますか？

部分的に行います。`brew install`、`brew upgrade`、`brew reinstall` の後、Homebrew は触れたパッケージに対してクリーニングを実行します。ただし `$HOMEBREW_NO_INSTALL_CLEANUP` が設定されている場合は除きます。フルクリーニングは `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS` の日数後にも実行され、既定は 30 です。それらの実行がインストールとアップグレードに結び付いているため、`brew` をめったに使わない Mac では古いダウンロードが長く残ります。それがキャッシュが数ギガバイトに達する方法です。

## 削除して再インストールするとどうなりますか？

何も壊れません。Homebrew が bottle または cask ファイルを再ダウンロードします。ダウンロード時間を払います。

## LightMac が Homebrew キャッシュで行うこと

LightMac は `~/Library/Caches/Homebrew/downloads` と `Cask` フォルダを再取得できるダウンロードとして扱い、アプリの Clean は最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。削除したものはすべてゴミ箱へ移動し、Undo で戻します。クリーニングで `brew install`、`uninstall`、`upgrade` を実行することは決してありません。クリーニングできるものは[LightMac がクリーニングするもの](/ja/safety/)にあります。

他のパッケージキャッシュは専用ページにあります。[npm、pnpm、Yarn](/ja/folders/npm-pnpm-yarn-caches/) と [Gradle、Cargo、Maven](/ja/folders/gradle-cargo-maven-caches/)です。それぞれの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Homebrew、[Manpage](https://docs.brew.sh/Manpage)。`brew cleanup` オプション、`brew --cache`、`HOMEBREW_CACHE`、`HOMEBREW_CLEANUP_MAX_AGE_DAYS`、`HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`、`HOMEBREW_NO_INSTALL_CLEANUP`。
- ローカル確認：`brew help cleanup`、`brew --cache`、`du -sh`。
