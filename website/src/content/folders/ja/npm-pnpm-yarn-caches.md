---
title: "npm、pnpm、Yarn キャッシュを削除できますか？パスとコマンド"
description: はい。npm、pnpm、Yarn キャッシュにはダウンロードのみが入っているため、次のインストールで再取得します。パス、正しいコマンド、_npx が違う理由を示します。
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: ダウンロードキャッシュははい。次のインストールで再取得します。~/.npm/_npx は違います。npx がそこからツールを実行するためです。
comesBack: 次回インストール時のダウンロード。そのため使う各パッケージで 1 回ネットワークが必要です。
lightmac: アプリの Clean は npm、pnpm、Yarn のダウンロードキャッシュを最近使ったものも含めて取ります。npx ツールと Yarn Berry グローバルキャッシュはユーザー待ちです。
measured: 当社の 1 台の Mac で 2026 年 12 月に ~/.npm/_cacache が 65 MB、pnpm ストアが 13 GB（v3 5.3 GB、v10 148 MB、v11 7.7 GB）
---

はい、npm、pnpm、Yarn キャッシュを削除できます。マネージャーがダウンロードしたパッケージが入っているため、最悪の結果は次回インストール時のダウンロードです。プロジェクト、その `node_modules` フォルダ、ロックファイルは入っていません。同じ領域で通常のキャッシュではないフォルダは 1 つ、`~/.npm/_npx` で、下記で扱います。

## 各パッケージマネージャーはキャッシュをどこに保持しますか？

| マネージャー | macOS での既定パス | ツールに聞く |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

npm の[ドキュメント](https://docs.npmjs.com/cli/v11/commands/npm-cache)では、キャッシュは POSIX システムで `~/.npm` にあり、データは `_cacache` という名前のフォルダにあるとされています。pnpm の[ストア設定](https://pnpm.io/settings/store)は macOS で既定で `~/Library/pnpm/store` です。ただし `$PNPM_HOME` または `$XDG_DATA_HOME` が設定されている場合は除きます。パスが違う場合は、それらの変数または `storeDir` 設定が理由です。推測せず、表のようにツールに聞きます。

## npm キャッシュをどう消去しますか？

`npm cache clean --force` を実行します。npm のドキュメントでは消去は「通常不要」と呼ばれています。キャッシュは自己修復し、破損したデータは削除されて再取得されるためです。`--force` フラグが必要です。キャッシュを消去すべきなのはディスク領域を取り戻すためだけであるためです。

代わりに確認するには `npm cache verify` を実行します。オフラインで動作し、不要になったデータを削除し、残りの完全性を確認します。当社の 1 台の Mac では `~/.npm/_cacache` は 65 MB であったため、多くの人にとっては小さいほうです。

## pnpm ストアをどう消去しますか？

`pnpm store prune` を実行します。システム上のどのプロジェクトも使っていないパッケージを削除します。pnpm の[ストアドキュメント](https://pnpm.io/cli/store)によれば、prune はプロジェクトに副作用がなく、削除したパッケージは必要になったときに再ダウンロードされます。アップデート後に pnpm が古いバージョンを保持するため、未使用パッケージは prune するまで蓄積するとも書かれています。

pnpm は[ハードリンクで](https://pnpm.io/symlinked-node-modules-structure)`node_modules` 内のすべてのファイルをストア内の 1 コピーに結ぶことで領域を節約します。これには 2 つの帰結があります。プロジェクトの `node_modules` はそれ自体では余分な領域をほとんど取りません。そしていずれかのプロジェクトがまだリンクしているパッケージは未使用ではないため、prune は残します。

当社の 1 台の Mac ではストアは 13 GB で、ストアバージョンの名前の付いた 3 フォルダでした。v3 が 5.3 GB、v10 が 148 MB、v11 が 7.7 GB です。`pnpm store path` は現在の pnpm が使うものを表示します。古いバージョンフォルダを説明する pnpm ドキュメントは見つかりませんでした。そのため他の 2 つは prune で安全と証明されたものではなく、確認すべき残り物として扱います。それらも残りのようなダウンロードデータですが、確実な方法は `pnpm store path` で、その隣に他に何があるか見ることです。

## Yarn キャッシュをどう消去しますか？

Yarn classic では `yarn cache clean` で[グローバルキャッシュを消去し](https://classic.yarnpkg.com/en/docs/cli/cache)、次の `yarn install` で再充填されます。`yarn cache dir` で場所が表示され、`yarn cache list` で中のパッケージが一覧表示されます。モジュール名を指定してそれらだけを消すこともできます。

Yarn Berry ではコマンドの挙動が違います。[yarn cache clean](https://yarnpkg.com/cli/cache/clean)は既定でプロジェクトごとのキャッシュを削除し、`--mirror` でグローバルミラーを代わりに削除し、`--all` で両方を削除します。既定の `enableGlobalCache: true` では、Yarn はプロジェクトではなく[グローバルフォルダにキャッシュファイルを保存します](https://yarnpkg.com/configuration/yarnrc)。`globalFolder` がその場所を設定します。消去後は `yarn install` を実行します。

## ~/.npm/_npx はなぜ違いますか？

同じ意味でのダウンロードキャッシュではありません。`npx` はツールをそこにインストールし、そのフォルダから実行します。`npx` で始まる MCP サーバーがその一例です。実行中にそのフォルダを削除すると、そのツールはモジュールを失います。npm には専用コマンドがあります。`npm cache npx ls` でエントリを一覧表示し、`npm cache npx rm` で一部またはすべてを削除し、`npm cache npx info` で 1 つを示します。先にそれを使うツールを終了します。

## LightMac がこれらのキャッシュで行うこと

npm キャッシュ（`~/.npm/_cacache` と `_prebuilds`）、pnpm ストアとそのメタデータキャッシュ、pnpm `dlx` インストール、Yarn classic キャッシュはダウンロードキャッシュで、アプリの Clean は最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。`~/.npm/_npx` と Yarn Berry グローバルキャッシュ（`~/.yarn/berry/cache`）は review とマークされ、ユーザー待ちになります。LightMac が削除するものはすべてゴミ箱へ移動し、Undo で戻します。一覧は[LightMac がクリーニングするもの](/ja/safety/)にあります。

関連：これらのキャッシュが供給するプロジェクトフォルダは[node_modules ページ](/ja/folders/node-modules/)にあり、他のパッケージキャッシュは[Homebrew キャッシュ](/ja/folders/homebrew-cache/)と[Gradle、Cargo、Maven](/ja/folders/gradle-cargo-maven-caches/)にあります。それぞれの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- npm、[npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache)。場所、`clean --force`、`verify`、`npx` サブコマンド、自己修復。
- pnpm、[pnpm store](https://pnpm.io/cli/store) と [ストア設定](https://pnpm.io/settings/store)。`store path`、`store prune`、既定の `storeDir`。
- pnpm、[シンボリックリンクされた node_modules 構造](https://pnpm.io/symlinked-node-modules-structure)。ストアへのハードリンク。
- Yarn classic、[yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache)。`dir`、`list`、`clean`。
- Yarn、[yarn cache clean](https://yarnpkg.com/cli/cache/clean) と [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc)。`--mirror`、`--all`、`enableGlobalCache`、`globalFolder`。
- ローカル確認：`npm cache --help`、`du -sh`。
