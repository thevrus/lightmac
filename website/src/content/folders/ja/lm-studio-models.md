---
title: "LM Studio はどこにモデルを保存しますか？削除できますか？"
description: はい。LM Studio はモデルを ~/.lmstudio/models に保持し、発行者とモデルごとに 1 フォルダです。lms get で再ダウンロードし、フォルダは My Models で変更します。
date: 2026-12-18
path: ~/.lmstudio/models
safe: はい。再ダウンロードを受け入れる場合に限ります。My Models からモデルを削除するか、そのフォルダを削除します。
comesBack: はい。lms get またはアプリ内ダウンローダーで。再ダウンロードが待ち時間です。
lightmac: Review のみ。モデルはワンクリック Clean に決して入りません。アプリの Clean はサーバーログとアプリキャッシュを取ります。
measured: 当社の 1 台の Mac で 2026 年 12 月に空でした（8 KB）
---

LM Studio はダウンロードしたモデルを `~/.lmstudio/models` に保持し、はい削除できます。各モデルはアプリから、または `lms get` で再ダウンロードされます。大きく、本当のコストは待ち時間であるため、領域が不足している場合はこのフォルダを確認する価値があります。

## LM Studio のモデルフォルダはどこにありますか？

LM Studio のインポートガイドではレイアウトは `~/.lmstudio/models/` の後に発行者フォルダ、モデルフォルダ、その中のモデルファイルと示されています。その例は `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf` です。そのレイアウトは Hugging Face からのモデルの命名に従います。

LM Studio のドキュメントは既定パスをルールとして述べていないため、コピーが使うフォルダは My Models タブで確認します。そのタブはフォルダを変更する場所でもあります。測定した Mac では `~/.lmstudio/models` は 8 KB で空でした。そのためサイズ数値は示されません。

LightMac は 2 番目の場所として `~/.cache/lm-studio/models` も探します。そのパスは LightMac の詳細であり、LM Studio のドキュメントから来たものではありません。

## ディスク上のモデルを一覧表示するにはどうしますか？

```
lms ls
```

LM Studio の CLI ドキュメントでは、機械にダウンロードしたモデルをサイズ、アーキテクチャ、パラメーターと一緒に一覧表示すると説明されています。`lms ls --detailed` でモデルごとに詳細が表示され、`--llm` と `--embedding` で種類ごとにフィルターでき、`--json` はスクリプト用です。

## モデルを再ダウンロードするにはどうしますか？

```
lms get <model>
```

ドキュメントでは `lms get` は検索とダウンロードと説明されています。`@` と量子化を追加して 1 つ選べます。例えば `llama-3.1-8b@q4_k_m` です。`--gguf` と `--mlx` で選択肢を 1 形式に絞ります。モデル名なしではスタッフおすすめが表示されます。

## モデルをどう削除しますか？

アプリ内で削除するか、モデルディレクトリ配下のフォルダを削除します。LM Studio の CLI ドキュメントでモデル削除用の `lms` コマンドは見つかりませんでした。そのローカルモデル一覧は chat、get、import、load、ls、ps をカバーします。そのため 1 つをお示しできません。

## モデルディレクトリをどう変更しますか？

LM Studio のダウンロードガイドによれば、モデルディレクトリは My Models タブで変更します。既存の発行者フォルダを同じレイアウトで新しいディレクトリへ移動するか、再ダウンロードします。`lms ls` はそこで設定したフォルダを読みます。

## LM Studio が他に書き込むものは何ですか？

| 対象 | 場所 | 戻ってきますか |
| --- | --- | --- |
| モデル | `~/.lmstudio/models` | 再ダウンロード |
| サーバーログ | `~/.lmstudio/server-logs` | サーバー実行時に書かれる |
| アプリキャッシュ | `~/Library/Caches` 内 | アプリが再構築する |

チャットは別のフォルダ `~/.lmstudio/conversations` で、LM Studio のチャットドキュメントによります。それらはあなたのデータであり、キャッシュではありません。

## LightMac が LM Studio で行うこと

`~/.lmstudio/models` と `~/.cache/lm-studio/models` のモデルは review にあります。LightMac はそれらを表示し、大きなダウンロードであるためユーザー待ちにします。`~/.lmstudio/server-logs` のサーバーログはジャンクでありワンクリック Clean に入り、アプリの Clean はアプリキャッシュを最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。LightMac が削除するものはすべてゴミ箱へ移動し、Undo で戻します。全文は[LightMac がクリーニングするもの](/ja/safety/)にあります。

他の場所でも pull したモデルは領域を 2 倍取ります。[Ollama モデル](/ja/folders/ollama-models/)と[Hugging Face キャッシュ](/ja/folders/huggingface-cache/)を参照してください。各開発者フォルダの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- LM Studio、[モデルをインポートする](https://lmstudio.ai/docs/app/advanced/import-model)。`~/.lmstudio/models/` レイアウト。
- LM Studio、[LLM をダウンロードする](https://lmstudio.ai/docs/app/basics/download-model)。My Models でモデルディレクトリを変更する。
- LM Studio、[lms get](https://lmstudio.ai/docs/cli/local-models/get) と [lms ls](https://lmstudio.ai/docs/cli/local-models/ls)。フラグと使い方。
- LM Studio、[CLI](https://lmstudio.ai/docs/cli)。`lms` コマンド一覧。
- LM Studio、[チャット](https://lmstudio.ai/docs/app/basics/chat)。会話フォルダ。
