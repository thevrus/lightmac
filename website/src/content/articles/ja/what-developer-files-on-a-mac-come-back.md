---
title: "Mac の開発ファイル：削除できるものと戻ってくるもの"
description: DerivedData、シミュレーター、node_modules、Docker イメージはほとんど戻ってきます。アーカイブ、ボリューム、ロックファイルの欠如は戻ってきません。各待ち時間を示します。
date: 2026-12-10
updated: 2026-12-18
---

Mac の大きな開発者フォルダのほとんどは戻ってきます。有用な問いは、どれだけ待つか、そしてどのフォルダがキャッシュではないかです。DerivedData は次のコンパイルで再構築されます。`node_modules` ツリーはロックファイルから戻ってきます。Xcode のアーカイブは戻ってきません。Docker ボリュームも、ロックファイルのないプロジェクトも戻ってきません。

## Xcode DerivedData を削除できますか？

はい。`~/Library/Developer/Xcode/DerivedData` はビルド出力です。コンパイル済み製品、インデックス、ログ、パッケージチェックアウトが入っています。ソース、git 履歴、アーカイブは入っていません。

Xcode 27 では Delete Derived Data メニュー項目が追加されました。[WWDC26 Xcode lab](https://developer.apple.com/videos/play/wwdc2026/8013/)では、視聴者が何年も手作業でフォルダを削除してきた後にチームへ感謝を述べました。Xcode チームの答えは保持する価値があります。ディスク不足はその正当な理由であり、スタックしたビルドもそうだということです。そうする必要はないのではないかとも述べました。削除は多くの場合、自分のバグでも相手のバグでも回避策であり、同じ失敗が戻ってくるなら習慣にせず報告を送るべきだということです。

開いているプロジェクトにはそのメニューを使います。代わりに Finder でフォルダを消す場合は、先に Xcode を終了します。各プロジェクトの次のビルドはフルビルドとなり、インデックス作成はやり直しです。それがコストのすべてです。

プロジェクト自体が消えていれば、再構築するものはありません。LightMac はその理由でその DerivedData フォルダをジャンクとして扱います。プロジェクトがまだディスクにあるフォルダが、待ち時間のあるケースです。

## iOS DeviceSupport と Xcode Archives を削除できますか？

DeviceSupport ははい。Archives はいいえです。`~/Library/Developer/Xcode/iOS DeviceSupport`（そして隣の watchOS フォルダ）には、接続したデバイスのデバッグシンボルが入っています。同じデバイスを再び接続すれば Xcode が再コピーします。それは待ち時間であり、失われたファイルではありません。

Archives は同じ領域のもう一方のフォルダで、キャッシュではありません。アーカイブはエクスポートまたはアップロードしたビルドです。その行に対する LightMac の注記は「出荷したビルド。そのビルドのシンボルが今後必要になるものを保持」です。そのビルドのシンボルが二度と不要だと確信したときだけ捨てます。何もそれを再作成しません。

## iOS シミュレーターを削除できますか？

起動できなくなったものだけです。他のシミュレーターの中身が分からない限りは削除しません。`~/Library/Developer/CoreSimulator/Devices` 配下のシミュレーターデバイスには、入れたアプリとデータが含まれます。それはキャッシュというより携帯電話に近いものです。LightMac はまだ起動できるシミュレーターをユーザーの選択に委ねます。simctl が利用不可と報告し、ランタイムがインストールされていないものは決して起動できません。その 1 つは cold として扱っても安全です。

ランタイム自体は大きいです。もう起動しないランタイムは Xcode から、または `simctl` で、1 つずつ削除します。CoreSimulator フォルダをゴミ箱へドラッグしないでください。インストール済みの一覧表示は読み取りのみです。

```
xcrun simctl runtime list
```

## node_modules を削除できますか？

はい、プロジェクトにロックファイルがある場合です。`node_modules` フォルダは 1 プロジェクトのインストール済み依存関係です。[npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/)は `package-lock.json`（または `npm-shrinkwrap.json`）を必要とし、既存の `node_modules` の内容を削除して、ロックファイルが示す通りに正確にインストールします。新しいロックファイルは書きません。Yarn、pnpm、Bun にはそれぞれのロックファイルがあり、同じ作業を行います。待ち時間はインストールで、パッケージが既にキャッシュされていなければ初回はネットワークが必要です。

プロジェクトの隣にロックファイルがないと、何もそのツリーを元通りに戻せません。LightMac はそのフォルダを提示しません。ロックファイルにコミットされていない変更のあるプロジェクトもユーザーに委ねられます。依存関係リストは専用画面で専用ボタンを備えます。ワンクリッククリーニングでプロジェクトのフォルダを取るのは、プロジェクトのファイルが 90 日間変わらず、何も開いていない場合のみです。詳細は[古いプロジェクトの node_modules を削除できますか？](/ja/folders/node-modules/)にあります。

パッケージマネージャーのダウンロードキャッシュは別のフォルダです。npm のキャッシュ、Yarn のキャッシュ、pnpm のストアです。次のインストールで再充填されます。キャッシュを削除してもプロジェクトの `node_modules` は削除されず、`node_modules` を削除してもキャッシュは空になりません。1 本のツリーのコピー 10 本はディスクブロックを共有することもあります。そのためサイズを合計した見出しは、実際に取り戻す領域ではありません。

## データを失わずに Docker の領域をどう空けますか？

イメージとビルドキャッシュは次に pull または build するときに戻ってきます。ボリュームは戻ってきません。ボリュームには Docker 内で作成したデータベースやその他のデータが入っています。`docker system df` で回収可能量が分かります。`docker system prune` は停止したコンテナ、未使用ネットワーク、宙に浮いたイメージ、ビルドキャッシュを削除し、最初に確認を求めます。そのコマンドからボリュームは外しておきます。

ディスクイメージファイル `Docker.raw` はこれらのいずれでもありません。Finder では使用中のバイトではなく最大サイズが表示されることがあり、それを削除するとすべてのイメージとコンテナが消えます。その区別は[ファイルを削除しても Mac のストレージが満杯のままになる理由](/ja/articles/why-mac-storage-numbers-disagree/)にあります。作業が終わったら Docker を終了することが速度の問題で、[Mac が遅いのはなぜですか？](/ja/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)にあります。

## Ollama はどこにモデルを保存しますか？削除できますか？

[Ollama は Mac では `~/.ollama/models`](https://docs.ollama.com/faq)にモデルを保存します。ただし `OLLAMA_MODELS` が別の場所を指している場合は除きます。`ollama ls` で一覧できます。`ollama rm` でモデルを削除します。フォルダ内のファイルを手作業で削除する代わりにそれを使います。モデルは `ollama pull` で戻ってきます。大きく、ログではありません。LightMac はワンクリッククリーニングにモデルを入れません。

Hugging Face は既定でハブキャッシュを `~/.cache/huggingface/hub` に保持します。その上のフォルダ `~/.cache/huggingface` は `HF_HOME` で、[Hugging Face によればそのフォルダにはトークンとキャッシュが入ります。](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) トークンファイルは `~/.cache/huggingface/token` です。モデルはハブキャッシュから、または `hf cache rm` で削除します。トークンファイルはそのままにしておきます。

## 待ち時間：1 つの表で

| 対象 | 戻ってきますか？ | 待ち時間 |
| --- | --- | --- |
| DerivedData、プロジェクトがまだディスクにある | はい、次のビルドで | フルビルドと新しいインデックス |
| DerivedData、プロジェクトが消えた | 再構築するものなし | なし |
| デバイスサポートシンボル | はい、そのデバイスを次に接続したとき | Xcode が行うコピー |
| Archives | いいえ | デバッグが必要になるビルドを保持する |
| まだ起動できるシミュレーター | その中にあるデータはあなたのもの | ユーザーの判断 |
| ランタイムが消えたシミュレーター | そのランタイムを再インストールした場合のみ | 数ギガバイトのダウンロード |
| ロックファイルのある `node_modules` | はい | `npm ci`、または Yarn、pnpm、Bun の同等品 |
| ロックファイルのない `node_modules` | いいえ | そのままにする |
| npm、Yarn、pnpm キャッシュ | はい、次のインストールで | ダウンロード |
| Docker イメージとビルドキャッシュ | はい、次の pull または build で | ダウンロードまたはビルド |
| Docker ボリューム | いいえ | そのままにする |
| Ollama または Hugging Face モデル | はい、ダウンロード | 多くの場合長い。Hugging Face トークンは残る |

各フォルダには、正確なパス、コマンド、LightMac の処理を備えた専用ページがあり、[フォルダ](/ja/folders/)に掲載されています。

その行でフォルダが戻ってこないと示されていれば、ワンクリッククリーニングには属しません。キャッシュの隣にあってもクリーナーが拒否しなければならないファイルは、[Mac クリーナーが決して削除してはいけないもの](/ja/articles/what-a-mac-cleaner-must-never-delete/)にあります。

## 出典

- Apple、[Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/)、WWDC26 セッション 8013。Delete Derived Data メニューと、Xcode チームがそれを必要としてほしくない理由。
- npm、[npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/)。ロックファイルを必要とし、既存の `node_modules` の内容を削除し、ロックファイルを書き換えない。
- Ollama、[よくある質問：モデルの保存場所](https://docs.ollama.com/faq)。macOS では `~/.ollama/models`。
- Hugging Face、[環境変数](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)。`HF_HOME` にはトークンとキャッシュが入ります。既定は `~/.cache/huggingface`。
- Docker Docs、[Docker Desktop for Mac に関するよくある質問](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。`docker system prune` が削除するものと、ディスクイメージを削除することで失われるもの。
