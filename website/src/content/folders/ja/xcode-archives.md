---
title: "Xcode Archives を削除できますか？Apple が出荷ビルドの保持を言う理由"
description: ビルドが App Store でも TestFlight でもない場合に限ります。Apple は配布するすべてのビルドのアーカイブ保持を求めます。クラッシュレポートにはその dSYM が必要だからです。
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: 出荷しなかったビルドに限ります。Apple は配布するすべてのビルドのアーカイブ保持を求めています。
comesBack: いいえ。アーカイブは一度作ったビルドです。後で同じソースを再ビルドしても同じ dSYM は得られません。
lightmac: Review のみで、ワンクリックでは決して取りません。LightMac はアーカイブも、プロジェクト内の .xcarchive ファイルも一覧表示し、判断を委ねます。
---

そのビルドを出荷しなかった場合に限ります。`~/Library/Developer/Xcode/Archives` には Product > Archive で作ったアーカイブが入り、Xcode ドキュメントでの Apple の指示は率直です。「You must retain the Xcode archive for each build of your app you distribute（配布するアプリの各ビルドについて Xcode アーカイブを保持しなければなりません）」。ほとんどの開発者フォルダと違い、アーカイブを作り直すものはありません。

## Xcode アーカイブの中身は何ですか？

アーカイブはアプリのビルドとそのデバッグ情報であり、`.xcarchive` バンドルとして保存されます。Apple の[アプリのアーカイブを作成する](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)によれば、配布するときに Xcode は選んだ方法のためにアーカイブの内容を再パッケージします。アーカイブすると、[Xcode がすべてのバイナリと `dSYM` ファイルを集め](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)、中に入れて保存します。

Archives オーガナイザーで見られます。Window > Organizer、アプリを選び、Products 配下の Archives をクリックします。ファイルは上記パス配下にあるため、Finder でも表示されます。

## Apple がアーカイブ保持を言うのはなぜですか？

クラッシュレポートのためです。バイナリとその `dSYM` ファイルはビルド UUID で結ばれ、UUID が同一の場合にのみ互換性があります。同じソースを別の Xcode バージョンまたはビルド設定で再ビルドすると UUID は一致しません。Apple のページには「配布する特定のビルド向けの `dSYM` ファイルを保持」するよう書かれています。

一致する dSYM がなければ、クラッシュレポートは 16 進アドレスの一覧です。正しい dSYM ファイルが Mac 上にあるときに Xcode はクラッシュレポートへシンボル名を追加します。Apple はまた、アーカイブがなければ「クラッシュレポートから問題を診断できない場合があります」と述べています。

## どのアーカイブを削除しても安全ですか？

| アーカイブ | 削除しても安全ですか？ |
| --- | --- |
| アップロードもエクスポートもしたことがないビルド | 通常ははい |
| TestFlight または App Store 上のビルド | dSYM を別の場所に保存した場合を除き保持する |
| 出荷した各バージョンの最新ビルド | 保持する |
| 誰も今後実行できないバージョンのビルド | ユーザーの判断 |

ビルドと一緒にシンボルをアップロードした場合、App Store Connect は Crashes オーガナイザーへ届けるクラッシュレポートにシンボル名を追加できます。また Archives オーガナイザーでアーカイブを選択し、[Apple の Xcode ヘルプ](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)によればデバッグシンボルをダウンロードして入れ込むこともでき、まだ持っているアーカイブに不足している場合に役立ちます。

アーカイブを捨てる前に dSYM をバイナリと照合します。

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

UUID が一致すれば、ペアが一組であることを意味します。

## アーカイブを削除すると領域はどれほど空きますか？

アプリによります。各アーカイブには完全なビルドとそのシンボルが入っているため、フォルダは出荷するバージョンごとに大きくなります。判断する前に確認します。このコマンドは読み取りのみです。

```
du -sh ~/Library/Developer/Xcode/Archives
```

測定した Mac には Archives フォルダがなかったため、このページではサイズを示しません。

## LightMac がアーカイブで行うこと

LightMac はアーカイブをワンクリックで取ることは決してありません。アーカイブは review ティアにあります。見えるよう一覧表示され、ユーザーが選んだときにのみ削除されます。`~/Library/Developer/Xcode/Archives` とプロジェクト内のいずれの `.xcarchive` も対象です。削除したものはゴミ箱へ移動し、Undo で戻しますが、Trash から空にしたアーカイブは戻ってきません。Clean で取れるものは[LightMac がクリーニングするもの](/ja/safety/)に一覧されています。

他の Xcode フォルダは消去してもより安全です。[DerivedData](/ja/folders/xcode-deriveddata/)は次のコンパイルで再構築され、[device support](/ja/folders/xcode-device-support/)はデバイス接続時に再コピーされます。各待ち時間は、[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Apple、[デバッグ情報を含めるためにアプリをビルドする](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。ビルド UUID、dSYM ファイルの保持、配布した各アーカイブを保持する指示。
- Apple、[アプリのアーカイブを作成する](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)。アーカイブとは何かと Archives オーガナイザー。
- Apple、[クラッシュレポートとデバイスログで問題を診断する](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs)。配布前にアーカイブを保持する。
- Apple、[デバッグシンボルをダウンロードする](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)。Xcode が選択したアーカイブへ dSYM ファイルを挿入する。
