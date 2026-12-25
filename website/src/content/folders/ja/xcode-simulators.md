---
title: "Xcode シミュレーターを削除できますか？デバイスとランタイム、安全に"
description: はい。ただし 1 つの名前の下に 2 種類の異なるものが隠れています。デバイスにはテスト用アプリとデータが入っています。ランタイムは大きな OS イメージで、Xcode が再ダウンロードできます。
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: 概ね安全です。ランタイムは再取得できるダウンロードです。デバイスには入れたアプリとデータが入り、それらは戻ってきません。
comesBack: ランタイムは Xcode から再ダウンロードされます。削除したデバイスは空の状態で作り直せます。そのアプリとデータは失われます。
lightmac: ワンクリック Clean はランタイムが削除され起動できなくなったシミュレーターのみを取ります。他のすべてのシミュレーターはユーザー待ちです。
measured: 当社の 1 台の Mac で 2026 年 12 月に CoreSimulator/Devices が 6 シミュレーター（2 ランタイム、iOS 26.5 と iOS 27.0）で 23 GB。最大のシミュレーターは 6.07 GB、最小は 2.35 GB、Xcode 27.3
---

はい、シミュレーターを削除できます。ただし「simulator」には 2 つの意味があり、動作が違います。ランタイムは OS イメージであり、求めるたびに Xcode が再ダウンロードします。デバイスは独自のアプリとデータを持つシミュレーション電話 1 台です。デバイスを削除することは、キャッシュを消すというより電話を消すことに近いです。

## シミュレーターデバイスとランタイムの違いは何ですか？

ランタイムは iOS（または watchOS、tvOS、visionOS）システムそのものです。デバイスは 1 つのランタイム上で実行するよう設定された iPhone のようなモデルです。

|  | デバイス | ランタイム |
| --- | --- | --- |
| 内容 | アプリ、設定、ファイルを持つシミュレーション電話 1 台 | デバイスが起動する OS イメージ |
| 場所 | `~/Library/Developer/CoreSimulator/Devices`、デバイスごとに 1 フォルダ | Xcode が管理し、そのフォルダ内にはない |
| 削除時に失うもの | テスト用アプリとそのデータ | ランタイム自体では何もなし。それ上に作られたデバイスは再インストールするまで起動しなくなり、LightMac の Clean はそれらを取る |
| 削除方法 | Device Hub、または `simctl delete` | Xcode > Settings > Components、または `simctl runtime delete` |

当社の 1 台の Mac では Devices フォルダは 2 ランタイム上の 6 シミュレーターで 23 GB でした。最大のシミュレーターは 6.07 GB、最小は 2.35 GB でした。`xcrun simctl runtime list` では 2 ランタイムが別々のディスクイメージとして表示され、その 23 GB には含まれていませんでした。

## 未使用ランタイムをどう削除しますか？

Xcode で Xcode > Settings を選び Components をクリックします。[Apple のドキュメント](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)によれば、Xcode はインストール済み各コンポーネントと、取り戻せるストレージを表示します。Other Installed Platforms 配下で、ランタイムの横の情報ボタンをクリックし Delete をクリックします。取り戻すには Get ボタンを使います。古いリリースには Add Platforms を使います。

Terminal からは、先に一覧表示します。一覧表示は読み取りのみです。

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` で削除オプションが分かります。特定のランタイム、`--notUsedSinceDays <days>`、`--unusable`、`--outdated` です。削除されずに削除されるものを表示する `--dry-run` もあります。先にそれを実行します。

## simctl delete unavailable は何を行いますか？

現在の Xcode では実行できないシミュレーターデバイスを削除します。`xcrun simctl help delete` では「現在の Xcode SDK がサポートしないデバイスを削除する」と説明されています。ランタイムを削除した後、それ上に作られたデバイスが起動手段なしで残り、このコマンドがそれらを消します。

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

最初のコマンドで利用不可とマークされたデバイスが分かります。同じヘルプ文には他の 2 形が挙げられています。`unused-default` で使われなかった既定デバイスを削除し、`all` で全デバイスを削除します。この方法で削除したデバイスは消えます。そのアプリとデータは戻ってきません。

## シミュレーターデバイスを削除しても安全ですか？

Mac とソースコードにとっては安全です。デバイス内のいずれもソースではありません。失うのはそこに設定したものです。サインイン済みのテストアカウント、手作業で埋めたデータベース、シードされたアプリ状態です。スクリプトから再構築できるなら、削除のコストはありません。再構築できないなら、デバイスを保持します。

常に新しいデバイスを作れます。Apple が[シミュレーションおよび物理デバイスの管理](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)で文書化している Device Hub は、インストール済みのいずれのランタイム向けにもシミュレーターを作成します。または `xcrun simctl create <name> <device type> [<runtime>]` も同じことを行います。新しいデバイスは空から始まります。

CoreSimulator フォルダを手作業でゴミ箱へドラッグしないでください。Xcode と `simctl` はデバイスリストを保持しており、背後で削除したフォルダは、何も指さないエントリを残します。

## LightMac がシミュレーターで行うこと

LightMac はシミュレーターデバイスを cold として扱い、ワンクリック Clean で取るのはランタイムが削除され起動できなくなった場合のみです。他のすべてのデバイスは、欲しいアプリやデータが入っている可能性があるためユーザー選択を待ちます。LightMac が削除したデバイスはゴミ箱へ移動し、Undo で戻します。

小さいシミュレーターファイルは通常のキャッシュです。各デバイスの `data/tmp` フォルダと `~/Library/Logs/CoreSimulator` はジャンクです。`CoreSimulator/Caches`、`~/Library/Developer/XCPGDevices` のプレイグラウンドシミュレーター、`~/Library/Developer/Xcode/UserData/Previews` の SwiftUI プレビューシミュレーターはキャッシュで、アプリの Clean は最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。そのランタイムのシミュレーターは次回起動時にキャッシュを再構築します。全文は[LightMac がクリーニングするもの](/ja/safety/)にあります。

近隣の Xcode フォルダは異なるルールに従います。[DerivedData](/ja/folders/xcode-deriveddata/)は次のビルドで戻るビルド出力であり、[device support](/ja/folders/xcode-device-support/)はその OS バージョンのデバイスが接続されたときに戻ります。各待ち時間については、[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)を参照してください。

## 出典

- Apple、[追加の Xcode コンポーネントをダウンロードしてインストールする](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)。Components 設定、取り戻せるストレージの数値、ランタイムの削除。
- Apple、[Device Hub でシミュレーションおよび物理デバイスを管理する](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)。シミュレーターの追加と削除。
- macOS 上の Xcode 27.3 で実行した `xcrun simctl help delete`、`xcrun simctl runtime help`、`xcrun simctl help create`。上記引用の削除およびランタイムオプション。
