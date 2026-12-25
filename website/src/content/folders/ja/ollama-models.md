---
title: "Ollama は Mac でどこにモデルを保存しますか？削除できますか？"
description: Ollama はモデルを ~/.ollama/models に保持します。ollama rm で削除し、後で pull し直します。ファイルを手作業で削除せず、OLLAMA_MODELS がフォルダを移動します。
date: 2026-12-18
path: ~/.ollama/models
safe: はい。再ダウンロードを受け入れる場合に限ります。Finder ではなく ollama rm を使うことで Ollama 自身の記録が正しく保たれます。
comesBack: はい。ollama pull で。再ダウンロードが待ち時間であり、モデルは大きいです。
lightmac: Review のみ。モデルはワンクリック Clean に決して入りません。アプリの Clean は Ollama ログとアプリキャッシュを取ります。
measured: 当社の 1 台の Mac で 2026 年 12 月に ~/.ollama/models が 46 GB、モデル 3 件が 7.7 GB、18 GB、23 GB
---

Ollama は Mac でモデルを `~/.ollama/models` に保存します。いずれも削除できます。`ollama pull` で再ダウンロードされるためです。そのためには `ollama rm` を使い、Ollama 自身のリストをディスクと同期させます。

## Ollama はモデルをどこに保持しますか？

Ollama の FAQ では macOS で `~/.ollama/models` とされています。当社の 1 台の Mac ではそのフォルダに 3 モデルで 46 GB（7.7 GB、18 GB、23 GB）があり、`ollama list` ではすべて 2 か月前に更新されたと表示されました。その中に `blobs` と `manifests` フォルダが見られました。blob はハッシュで名付けられたファイルであるため、Finder からはどのモデルがどのファイルを所有するか分かりません。

## モデルをどう確認し削除しますか？

```
ollama list
ollama rm MODEL
```

`ollama list` では各モデルとサイズ、更新時刻が表示されます。`ollama rm` のヘルプ文は「Remove a model」と読み、1 つ以上のモデル名を取り、そのため `ollama rm gemma4` が Ollama CLI ドキュメントの形です。

取り戻すには次のとおりです。

```
ollama pull MODEL
```

## blobs フォルダ内のファイルを手作業で削除できますか？

削除しないでください。blob 名はハッシュであり、マニフェストがそれらを指しています。手作業で削除したファイルにより、`ollama list` にはまだ表示されるが実行に失敗するモデルが残ることがあります。`ollama rm` は、自分が所有するものを知っている Ollama を通してモデルを削除します。Ollama のドキュメントで blob がモデル間でどう共有されるかは見つけられなかったため、その詳細は省き、次のことだけを言います。コマンドを使います。

## モデルを別のドライブへどう移動しますか？

`OLLAMA_MODELS` を希望するフォルダに設定します。Ollama の FAQ によれば、Ollama を macOS アプリとして実行する場合は、環境変数を `launchctl` で設定し、次にアプリを再起動します。

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

新しい場所は空から始まるため、モデルを新しいフォルダへコピーするか pull し直します。移動後は、古い `~/.ollama/models` が消去すべきフォルダです。

## めったに使わないモデルを削除する価値はありますか？

通常は、領域が不足していればはい。その Mac ではモデル 3 件で 46 GB を取り、それぞれは既知のサイズのダウンロード 1 回で取り戻せます。先週開いたモデルは削除すべきものではありません。2 か月前のモデルで、それ以来実行していないものが削除すべきものです。

| 対象 | 場所 | 戻ってきますか |
| --- | --- | --- |
| モデル | `~/.ollama/models` | `ollama pull MODEL`、完全なダウンロード |
| ログ | `~/.ollama/logs` | Ollama 実行時に再書き込み |
| アプリキャッシュ | `~/Library/Caches/com.electron.ollama`、`~/Library/Caches/ollama` | アプリが再構築する |

## LightMac が Ollama で行うこと

モデルは review にあります。大きくキャッシュではないため、LightMac はそれらを表示しユーザー選択を待ちます。`~/.ollama/logs` の Ollama ログはジャンクでありワンクリック Clean に入ります。アプリの Clean は `~/Library/Caches/com.electron.ollama` と `~/Library/Caches/ollama` のアプリキャッシュを、最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。LightMac が削除するものはすべてゴミ箱へ移動し、Undo で戻します。全文は[LightMac がクリーニングするもの](/ja/safety/)にあります。

他のローカルモデルフォルダも同じ方法で動作します。[LM Studio モデル](/ja/folders/lm-studio-models/)と[Hugging Face キャッシュ](/ja/folders/huggingface-cache/)は両方ともユーザー待ちです。Docker のモデルランナーも使う場合は[Docker.raw](/ja/folders/docker-raw/)を参照してください。すべての開発者フォルダの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Ollama、[よくある質問](https://docs.ollama.com/faq)。macOS でのモデル場所、`OLLAMA_MODELS`、Mac アプリ用に `launchctl` で変数を設定すること。
- Ollama、[CLI リファレンス](https://docs.ollama.com/cli)。`ollama pull`、`ollama rm`、`ollama ls`。
- ローカル実行の `ollama --help` と `ollama rm --help`。コマンド一覧と `rm` の使い方。
