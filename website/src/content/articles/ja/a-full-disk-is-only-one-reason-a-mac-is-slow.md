---
title: Mac が遅いのはなぜ？ディスクが満杯なのは理由のひとつにすぎない
description: Mac が遅い原因には一覧があり、クリーナーはその中には入っていません。ディスクが満杯な状態とメモリ圧迫、ログインアイテム、Spotlight、仮想マシンをどう見分けるか。
date: 2026-12-10
updated: 2026-12-11
---

Apple は Mac の動作が遅くなる理由を 5 つ挙げています。クリーナーはその中には入っていません。起動ディスクの空き不足、もっとメモリを必要とするアプリ、この Mac に合わないアプリ、開いたままのアプリ、ディスクの問題です。キャッシュを消すとディスク領域が戻ります。アプリは次に開いたときにキャッシュを作り直します。

## 遅さに合うチェックはどれか

再現できることを 1 つ行います。同じプロジェクトを開き、同じアプリを切り替え、同じファイルを読み込みます。そのうえで、見えているものに当てはめます。

| 目立つ症状 | 確認する場所 | Apple の推奨対処 |
| --- | --- | --- |
| ストレージがほぼ満杯で、保存やインストールが止まる | システム設定、一般、ストレージ | ファイルを別のディスクへ移動する、または不要なファイルを削除する |
| アプリの切り替えが引っかかり、メモリグラフが黄色または赤色 | アクティビティモニタ、メモリ | 使っていないアプリを終了する。赤色は RAM 増設が必要な目安 |
| ログイン直後の 1 分間が遅い部分 | ログイン項目と拡張機能 | 不要な項目をオフにする。ログイン時に Shift を 1 回押すと、それなしでログインできる |
| Spotlight が「インデックス作成中」と表示し、ファンやディスクが忙しいまま | Spotlight ウィンドウ（Command-Space） | そのままにしておく。大きなディスクでは数時間、ときには数日かかることがある |
| 1 つのプログラムが忙しく、Docker や別の仮想マシンが開いている | アクティビティモニタ、CPU | 作業が終わったらそのプログラムを終了する |

下の行はそれらのチェックそのもので、クリーナーには見えない部分も含んでいます。

## ディスクが満杯だと Mac は遅くなりますか？

はい、起動ディスクがほぼ満杯の場合です。[Apple は起動ディスクを最初に挙げています。](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) 空き領域が足りなければ、ファイルを別の場所へ移動し、不要なものを削除します。ストレージ設定では、ファイルを iCloud に保持することや大きなファイルを示すことも提案されます。Apple は「十分な」空きを何パーセントとすべきか公表していません。256 GB のディスクと 2 TB のディスクでは、同じ使用率でも同じ問題ではありません。

ここが、領域と速度が接する唯一の場所です。[スワップは起動ディスクの領域](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac)で、RAM の外へデータを出し入れするために使われます。メモリ不足とディスク領域不足の両方を抱えた Mac には、そのデータを置く場所がありません。その場合、領域を空けると速度も上がります。制限になっていたのがディスクだったためです。

そのバイトを当てにしているなら、ゴミ箱を空にします。それまでは[使用中として数えられます。](https://support.apple.com/en-us/102624) その領域を空けるときに削除してはいけないものは、[Mac クリーナーが削除してはいけないもの](/ja/articles/what-a-mac-cleaner-must-never-delete/)にあります。

## RAM を空けると Mac は速くなりますか？

いいえ。Apple によれば、空きメモリがそれ自体で Mac を速くすることはありません。アクティビティモニタを開き、メモリをクリックして、他の数値より先に下部のグラフを読みます。[Apple の読み方：](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- 緑：Mac が RAM を効率よく使っている。
- 黄色：いずれ RAM 増設が必要になる可能性がある。
- 赤：RAM 増設が必要。

同じガイドには、空きメモリや未使用メモリがそれ自体でコンピュータを速くすることはないとあります。macOS は手元のメモリを使うことで性能を出しています。キャッシュファイルは、未使用メモリにファイルを保持してアプリの再開を速くするものです。何かが上書きするまで残ります。

「RAM を解放する」ユーティリティは、そのキャッシュファイルを捨てています。数値は上がります。次回の起動で、Apple が避けようとしたコストを払います。実際に大きいアプリを終了します。日常の作業でメモリ圧迫が赤のままなら、Mac にはメモリ増設が必要か、一度にこなす作業量を減らす必要があります。Apple silicon では後から RAM を増設できないのが一般的です。Apple のページには、Option を押しながらシステム情報開き、メモリをクリックして、アップグレード可能なメモリを読むよう書かれています。

LightMac の「My Mac」画面は同じカーネル信号を 3 語で示します。通常：開いているアプリに十分な余裕がある。ビジー：macOS がメモリを絞って追いつこうとしており、まだ何もする必要はない。タイト：アプリが遅くなる可能性があり、数個閉じると改善する。LightMac がメモリを空にすることはありません。

## ログイン直後に Mac が遅いのはなぜですか？

最初の 1 分間が遅く、その後は問題ない Mac は、開くよう指示したものをまだ開いていることがよくあります。ログイン項目にはアプリ、ドキュメント、フォルダ、サーバーがあります。App のバックグラウンドアクティビティは、アプリが閉じている間も作業を許可されたアプリの一覧で、更新の確認や同期などを行います。

両方のリストはシステム設定、一般の[ログイン項目と拡張機能](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)にあります。ログイン項目を削除するには選択して削除ボタンをクリックします。項目なしでログインをテストするには、Log In をクリックするときに[Shift を押します](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)。ログインウィンドウが表示されない場合は、起動プログレスバーの間 Shift を押し続けます。デスクトップが表示されたら Shift を離します。このスキップは 1 回のログイン限りです。リストは変わりません。起動エージェント、デーモン、削除済みアプリの残りは別のリストで、[Apple 以外に Mac と一緒に起動するもの](/ja/articles/what-starts-with-your-mac-besides-apple/)にあります。

LightMac は、既に削除したアプリの残りも含め、Mac の起動時に始まるものを表示できます。このリストは読み取り専用です。項目をオフにするのは、やはりその「システム設定」画面です。

## Spotlight のインデックス作成が Mac を遅くしていますか？

Spotlight は Mac 上に専用のインデックスを作ります。2026 年 8 月 25 日更新の[Apple のページ](https://support.apple.com/en-us/102321)によれば、インデックス作成は Mac を初めて設定したとき、ソフトウェアアップデート後、データが変わったとき（新しいアプリ、新しいメール、新しいメッセージなど）に実行されます。データ量が多い場合は数時間、ときには数日かかることがあります。後続の更新は速くなります。使用していないとき、電源に接続されているとき、Wi-Fi または Ethernet に接続されているときに早く終わります。

その最中に Command-Space を押します。Spotlight ウィンドウの上部にインデックス作成中の行があれば、これがそのジョブです。そのままにしておきます。

一日中変わるフォルダがあるとインデックスの更新が続きます。Apple によればインデックスはデータの変化に合わせて更新されるためです。ビルド出力や依存関係フォルダがその種のフォルダです。何が戻ってきて何が戻ってこないかは、[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。遅さはそれらを書き換える作業に属し、捨てることができるキャッシュには属しません。

ログイン直後の数分は見誤りやすいものです。Howard Oakley は 2026 年 2 月 10 日に macOS 26.2 を動かす Mac mini M4 Pro でログイン後約 11 分間 Spotlight のプロセスを記録し、忙しい区間の多くは効率コアにあり、同じ時間帯に日次の XProtect スキャンと最初の Time Machine バックアップもあったと述べました。[メモはこちらです。](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) ログイン直後の `mdworker` の急増だけでは、インデックスが壊れているとは言えません。

## Docker は Mac を遅くしますか？

仮想マシンが動いている間は、遅くすることがあります。Mac 上の Docker Desktop は Linux 仮想マシンの中でコンテナを実行します。[その設定](https://docs.docker.com/desktop/settings-and-maintenance/settings/)では、その VM に Mac のメモリの半分が既定で割り当てられます。アクティビティモニタにはゲスト全体で 1 つのプロセスとして表示されます。その中にあるデータベースが独自の行として見えることはありません。

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/)は既定でオンです。コンテナが一定期間（変更していなければ 5 分）実行されなければ、Docker は VM を停止します。Docker によれば、これによりホストの CPU とメモリ使用量が 2 GB 以上削減されます。Docker のステータスアイコンに月アイコンがあれば VM は停止しています。コンテナを開始するコマンドが VM を起こし、最初のは約 3 秒から 10 秒かかります。

Resource Saver がオフの場合、またはコンテナがまだ実行中の場合は、VM が起動したままで、Docker を見ていなくても Mac がそのメモリを使います。作業が終わったら Docker Desktop を終了します。それが速度対策です。Docker のディスクイメージを削除することは別の、破壊的な行為です。[Docker の Mac FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)によれば、ディスクイメージの最大サイズを下げるとイメージが削除され、それと一緒にすべてのコンテナとイメージも失われます。他のツールも、そのファイルが使用している領域ではなく、最大サイズを報告します。それらのストレージ数値がどう食い違うかは、[ファイルを削除しても Mac のストレージが満杯のままになる理由](/ja/articles/why-mac-storage-numbers-disagree/)にあります。

## Mac をクリーニングすると速くなりますか？

ディスクが満杯すぎた場合に限ります。クリーニングで領域が戻るのは、ファイルが実在するキャッシュ、古いログ、再ダウンロードできるインストーラーだった場合です。速度が戻るのは、起動ディスクが作業に必要なほど満杯だった上記のケースだけです。ディスクが半分空いておりメモリグラフが赤色の Mac は、クリーナーが `~/Library/Caches` を削除しても速くなりません。キャッシュを削除したアプリの次回起動が遅くなるだけです。

目の前の Mac に合う表の行を見つけます。その 1 つだけを変えます。同じタスクを繰り返します。何も変わらなければ、その行は誤った原因でした。

## 出典

- Apple、[Mac の動作が遅い場合](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)。
- Apple、[アクティビティモニタでメモリ使用量を表示](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac)。スワップ、キャッシュファイル、メモリ圧迫グラフ。
- Apple、[Mac に RAM 増設が必要かどうかを確認](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)。緑、黄色、赤色、そして空きメモリだけでは Mac が速くなるわけではないという注記。
- Apple、[Mac のストレージ領域を空ける](https://support.apple.com/en-us/102624)。2026 年 10 月 16 日更新。
- Apple、[ログイン項目と拡張機能](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)。
- Apple、[ログイン時に項目を自動で開く](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac)。Shift キーによるスキップ。
- Apple、[Spotlight のインデックス作成について](https://support.apple.com/en-us/102321)。2026 年 8 月 25 日更新。
- Howard Oakley、[バックグラウンドで：Spotlight のインデックス作成](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/)、2026 年 2 月 10 日。
- Docker Docs、[Docker Desktop の設定を変更する](https://docs.docker.com/desktop/settings-and-maintenance/settings/)。メモリ制限の既定はホストのメモリの半分。
- Docker Docs、[Resource Saver モード](https://docs.docker.com/desktop/use-desktop/resource-saver/)。
- Docker Docs、[Docker Desktop for Mac に関するよくある質問](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。ディスクイメージと、その最大サイズを下げることで削除されるもの。
