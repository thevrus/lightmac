---
title: "Xcode iOS DeviceSupport を削除できますか？中身と戻るもの"
description: はい。DeviceSupport フォルダは接続したデバイスのシンボルのコピーです。Xcode が次にその OS バージョンが接続されたときにゆっくり再コピーします。
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: はい。プロジェクトやアーカイブではなく、接続したデバイスのシンボルファイルが入っています。
comesBack: はい。その OS バージョンを持つデバイスが次に接続されたときにデバイスから再コピーされます。その後の初回接続は遅くなります。
lightmac: ワンクリック Clean はプラットフォームごとに最新の OS バージョンを保持し、古いものを 60 日間未使用になった後に取ります。
---

はい、`~/Library/Developer/Xcode/iOS DeviceSupport` を削除できます。Xcode に接続したデバイスの OS 用のデバッグシンボルのキャッシュです。あなたのものは入っていません。その OS バージョンを持つデバイスを再接続すればシンボルは再コピーされ、その初回接続は遅くなります。

Apple はこのフォルダを文書化していないため、このページではフォルダの用途と LightMac が観測したことだけを述べます。内部仕様の約束はしません。

## iOS DeviceSupport の中身は何ですか？

接続したデバイスの OS バージョンごとに 1 フォルダ、さらに他のプラットフォーム用が隣にあります。各フォルダにはその OS 用シンボルが入り、Xcode がデバイス上でアプリをデバッグするときに使います。アプリが呼ぶシステムコードはプロジェクトにはなく、それらのシンボルがそれを説明します。

| フォルダ | プラットフォーム |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone と iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | デバッグする他の Mac |

4 つすべてをすべての Mac で見るわけではありません。フォルダはデバイスを接続したプラットフォームに対してのみ存在します。当社の 1 台の Mac ではいずれも存在しませんでした。物理デバイスが接続されたことがなかったためです。

## DeviceSupport を削除しても安全ですか？

はい。これらのファイルはコピーであり、デバイスが原本です。OS バージョンが古く、それを動かすデバイスがない場合は、そのフォルダが二度と必要にならないことがあります。必要な場合、Xcode が再取得します。通常のコストは、Xcode がデバイスをデバッグ用に準備する間の待ち時間です。

手作業でフォルダを消す前に Xcode を終了します。削除中のフォルダへ Xcode が書き込むことを避けるためです。

## どれほど領域を取り戻せますか？

接続した OS バージョンごとにフォルダがあるため、複数のリリースを経て更新された電話は複数を残すことがあります。判断する前に自分のフォルダの大きさを確認します。

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

そのコマンドは読み取りのみです。もうデバイスがないバージョンのフォルダが、削除する価値のあるものです。最新のバージョンが次回接続で最も必要になる可能性があるものです。

## LightMac が DeviceSupport で行うこと

LightMac は各プラットフォームフォルダで最新の OS バージョンを保持し、そのままにします。古いバージョンは 60 日間未使用になった後にワンクリック Clean に入ります。そのシンボルキャッシュは 3 日後に取ります。削除したものはすべてゴミ箱へ移動し、Undo で戻します。

そのルールはおそらく使うフォルダを保持し、通り過ぎたものを消します。Clean で取れるものの一覧は[LightMac がクリーニングするもの](/ja/safety/)にあります。

## DeviceSupport はシミュレーターやアーカイブと同じですか？

いいえ。DeviceSupport は物理デバイス向けです。[シミュレーター](/ja/folders/xcode-simulators/)は別のフォルダであり、シミュレーターデバイスには戻ってこないアプリとデータが入っています。[Archives](/ja/folders/xcode-archives/)は出荷したビルドであり、Apple は保持するよう求めています。3 つのうち、DeviceSupport が自ら戻ってくるものです。

各開発者フォルダが戻るまでの時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Apple、[デバッグ情報を含めるためにアプリをビルドする](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。デバッグシンボルとは何か、なぜデバッグに必要なのか。
- Apple、[Device Hub でシミュレーションおよび物理デバイスを管理する](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)。物理デバイスと Xcode のペアリング。
- Apple は DeviceSupport フォルダ自体向けのページを公開していません。フォルダ名とプラットフォームごとの同種フォルダは、当社の Mac を確認し LightMac のルールから得たものです。
