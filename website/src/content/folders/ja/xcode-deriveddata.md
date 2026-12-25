---
title: "Xcode DerivedData を削除できますか？中身とコスト"
description: はい。~/Library/Developer/Xcode/DerivedData はビルド出力です。削除するとプロジェクトごとにフルビルド 1 回と新しいインデックスがコストになり、あなたのものは入りません。
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: はい。ビルド出力、インデックス、ログが入っています。ソース、git 履歴、アーカイブは入っていません。
comesBack: 古いビルドログとテストログを除くすべて。各プロジェクトの次のビルドはフルビルドとなり、インデックス作成はやり直しです。
lightmac: アプリの Clean は DerivedData を取ります。Xcode を閉じていれば最近のフォルダも対象です。削除されたプロジェクトのフォルダはすぐに取ります。
measured: 当社の 1 台の Mac で 2026 年 12 月に既定フォルダが 1.6 MB、同じ種類の出力が 1 Swift パッケージ内に 1.4 GB
---

はい、Xcode DerivedData を削除できます。`~/Library/Developer/Xcode/DerivedData` は Xcode がビルドしたものを置く場所です。コンパイル済み製品、コードインデックス、ビルドログ、Swift パッケージチェックアウトです。そのいずれもソースではありません。削除すると各プロジェクトの次のビルドはゼロから始まります。それがコストのすべてです。

## DerivedData の中身は何ですか？

プロジェクトごとに 1 フォルダで、プロジェクト名にハッシュを加えた名前（例えば `MyApp-abcdefghijklmnop`）です。その中には次があります。

| フォルダ | 内容 |
| --- | --- |
| `Build` | コンパイル済みアプリ、フレームワーク、中間オブジェクトファイル |
| `Index.noindex` | コード補完、定義へ移動、検索の背後にあるインデックス |
| `Logs` | Xcode の Report ナビゲーターにあるビルド、テスト、実行ログ |
| `SourcePackages` | チェックアウトした Swift パッケージとダウンロードしたバイナリアーティファクト |

プロジェクトフォルダの隣には `ModuleCache.noindex` や `CompilationCache.noindex` のような共有キャッシュがあります。すべてのプロジェクトがこれらを使い、次のビルドで再充填されます。

## DerivedData を削除しても安全ですか？

はい。古いビルドログとテストログを除き、失われるものはありません。ビルドがすべてを再書き込みします。Finder で消す場合は先に Xcode を終了します。そうでなければ Xcode が削除したばかりのフォルダへ書き込むことがあります。

Xcode 27 では Delete Derived Data メニュー項目が追加され、開いているプロジェクトのフォルダを消去します。[WWDC26 Xcode lab](https://developer.apple.com/videos/play/wwdc2026/8013/)では、Xcode チームがそれを使う正当な理由を 2 つ挙げました。ディスク不足であること、またはビルドがスタックしていることです。失敗を直すために消すのは通常バグの回避であり、繰り返し現れる失敗はバグレポートに値するとも述べました。

## DerivedData をどう削除しますか？

狭い順から広い順に 3 方法：

1. Xcode 27 では、開いているプロジェクトに Delete Derived Data を使う。
2. フォルダを見るには、Xcode > Settings > Locations へ行き、Derived Data パスの横の矢印をクリックする。
3. すべて消すには、Xcode を終了し実行する：

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

そのコマンドはゴミ箱をスキップします。Finder でフォルダをゴミ箱へドラッグしても同じ作業を行い、取り消せます。

## DerivedData フォルダがほぼ空なのはなぜですか？

当社の 1 台の Mac では既定フォルダは 1.6 MB で、共有キャッシュ 2 件だけでした。ビルド出力は別の場所にありました。Terminal でビルドした Swift パッケージは、DerivedData のようなレイアウト（`Intermediates.noindex`、`Products`、`ModuleCache.noindex`）で独自の `.build/out` フォルダに 1.4 GB を置きました。`swift build --help` に理由が示されています。既定のビルドエンジンは Swift Build で、Xcode が使うのと同じエンジンであり、パッケージの `.build` フォルダへ書き込むということです。`xcodebuild -derivedDataPath <folder>` を渡すビルドスクリプトも意図的に同じことを行います。

`~/Library/Developer/Xcode/DerivedData` を消しても、それらのフォルダには触れません。ビルドキャッシュが小さいと判断する前に、プロジェクト内に `.build` フォルダと DerivedData という名前のフォルダがないか確認します。

## DerivedData を削除すると Xcode は速くなりますか？

それ自体では速くなりません。その後の初回ビルドはキャッシュがないため遅くなります。それ以降のビルドは通常の速度で実行されます。それを消すことで直せるのは壊れた状態です。古いインデックス結果、クリーン開始まで失敗するビルド、更新を拒むプレビューです。それが問題でなければ、得られるのはディスク領域だけです。

## LightMac が DerivedData で行うこと

LightMac は各 DerivedData フォルダがどのプロジェクトに属するか読み取ります。プロジェクトがディスクから消えている場合、そのフォルダを将来再構築するものはないため、ワンクリッククリーニングに即座に入ります。プロジェクトがまだ存在する場合、Xcode を開いている間、アプリの Clean は最近使ったフォルダに触れません。Xcode を閉じていると最近のプロジェクトのフォルダを取ることがあり、次のビルドはフルビルドになります。`clm` コマンドはフォルダが 3 日間未使用になるまで待ちます。LightMac が削除するものはすべてゴミ箱へ移動し、Undo で戻します。クリーニングできるものの全文は[LightMac がクリーニングするもの](/ja/safety/)にあります。

他の大きな Xcode フォルダは違う動作をします。[シミュレーター](/ja/folders/xcode-simulators/)には入れたアプリとデータが入っています。[device support](/ja/folders/xcode-device-support/)はそのデバイスを再び接続したときにのみ戻ってきて、[アーカイブ](/ja/folders/xcode-archives/)は決して戻ってきません。各開発者フォルダを削除した後の待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Apple、[Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/)、WWDC26 セッション 8013。Delete Derived Data メニューと、Xcode チームがいつ使うべきだと思うか。
- Apple、`xcodebuild(1)` man ページ（Terminal で `man xcodebuild`）。`-derivedDataPath` が派生データ用フォルダを設定する。
- Swift、[Swift Build](https://github.com/swiftlang/swift-build)、Xcode の背後にあるビルドエンジンであり、既定では `swift build` のもの。Swift 6.4 で `swift build --help` により確認。
