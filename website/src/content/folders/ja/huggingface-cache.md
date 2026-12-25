---
title: "Hugging Face キャッシュを削除できますか？モデルとトークンの場所"
description: はい。~/.cache/huggingface/hub には再ダウンロード可能なモデルとデータセットが入っています。hf cache rm で削除し、上位フォルダのトークンファイルはそのままにします。
date: 2026-12-18
path: ~/.cache/huggingface
safe: hub、datasets、xet は次回使用時に再ダウンロードされるためはい。その隣のトークンファイルはいいえ。
comesBack: はい。ライブラリが次にモデルまたはデータセットを求めると再ダウンロードします。
lightmac: Review のみ。hub、datasets、xet は一覧表示され、ワンクリック Clean には決して入らず、トークンファイルはリストに決して入りません。
measured: 当社の 1 台の Mac で 2026 年 12 月に空でした（0 バイト）
---

はい、Hugging Face キャッシュの中身を削除できます。`~/.cache/huggingface/hub` には、何かが求めると次に再ダウンロードされるモデルとデータセットが入っています。保持すべきファイルは 1 つだけ、トークンで、上のフォルダにあります。

## Hugging Face は Mac でどこにモデルを保存しますか？

既定では `~/.cache/huggingface/hub` です。Hugging Face のドキュメントでは上のフォルダを `HF_HOME` と呼び、トークンとキャッシュが入ると述べています。`XDG_CACHE_HOME` が設定され `HF_HOME` が設定されていない場合、ホームは `$XDG_CACHE_HOME/huggingface` になります。

| フォルダまたはファイル | 変数 | 内容 |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | 以下すべての親 |
| `hub` | `HF_HUB_CACHE` | Hub からのモデル、データセット、スペース |
| `datasets` | `HF_DATASETS_CACHE` | `datasets` ライブラリが読み込むデータセット |
| `xet` | `HF_XET_CACHE` | Xet ストレージレイヤーからのアップロードシャードとステージングデータ |
| `assets` | `HF_ASSETS_CACHE` | 前処理データなど、他のライブラリがキャッシュするファイル |
| `token` | `HF_TOKEN_PATH` | アクセストークン |

測定した Mac のキャッシュは空だったため、サイズ数値は示されません。モデルは通常それぞれ数 GB あるため、`transformers` や `diffusers` を実行した Mac ではこのフォルダを見る価値があります。

## キャッシュの中身はどう確認しますか？

```
hf cache ls
```

既定ではリポジトリごとにグループ化し、サイズ、最終アクセス時刻、最終更新時刻を表示します。`--revisions` を追加するとすべてのスナップショットを一覧表示します。フィルターはサイズと経過日数を取ります。例えば `--filter "size>1GB"` や `--filter "accessed>30d"` です。`--sort size:desc` で大きいものから先に表示します。

## 一部を安全に削除するにはどうしますか？

`hf cache rm` を使います。`model/bert-base-cased` のようなリポジトリまたはリビジョンハッシュを取り、削除前に確認し、プレビューがあります。

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

完全に削除するため、ゴミ箱の手順はありません。1 年間使われなかったものをすべて消すには、ドキュメントでは `ls` と組み合わせます。

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

単一の GGUF 量子化のような 1 ファイルを削除するには `hf://` ファイル URI を渡します。Hugging Face によれば、そのファイルは次に必要になったときに再ダウンロードされます。

`hf cache prune` は、ブランチやタグが指していないリビジョン、中断したダウンロードの残り `.incomplete` ファイル、キャッシュ済みリポジトリが使っていない共有 blob を削除します。`--dry-run` も取ります。

## キャッシュフォルダがシンボリックリンクだらけなのはなぜですか？

リポジトリフォルダごとに、`snapshots` に `blobs` 内のファイルを指すシンボリックリンクが入っています。2 つのリビジョンで同じファイルは 1 回だけ保存されます。そのためスナップショットフォルダを手作業で削除すると blob が残ることがあり、`hf cache rm` が優れた方法である理由です。他のキャッシュ済みリビジョンが使わない場合にのみ blob を削除します。Hugging Face は `CACHEDIR.TAG` ファイルも書き、バックアップツールにフォルダが再ダウンロード可能であることを伝えます。

## xet フォルダを削除できますか？

はい。Hugging Face ガイドによれば、Xet が使用する領域を取り戻すため、またはキャッシュの問題をデバッグするために、`xet` ディレクトリを完全に削除できます。アップロード用のシャードとステージングデータが入り、ダウンロード済みファイルは `hub` に残ります。アップロードが中断された場合、やり直しが必要になることがあります。

## トークンファイルを削除できますか？

できますが、その場合ログアウトされ、再ログインするまでゲートモデルやプライベートモデルはダウンロードされません。LightMac はそれを一覧に表示しません。ファイルは `~/.cache/huggingface/token` か、または `HF_TOKEN_PATH` が指す場所です。環境変数 `HF_TOKEN` が設定されている場合、その値がファイルより優先されます。

## LightMac が Hugging Face キャッシュで行うこと

`~/.cache/huggingface/hub`、`datasets`、`xet` は review にあります。サイズと一緒に表示され、大きなモデルはダウンロードに時間がかかるためユーザー選択を待ちます。ワンクリック Clean の一部ではありません。トークンファイルはリストに決して入りません。LightMac が削除するものはすべてゴミ箱へ移動し、Undo で戻します。全文は[LightMac がクリーニングするもの](/ja/safety/)にあります。

モデルをローカルで実行している場合、保管場所は複数がおそらくあります。[Ollama](/ja/folders/ollama-models/) と [LM Studio](/ja/folders/lm-studio-models/) がそれぞれ、ここでも pull したモデルのコピーを保持します。それぞれの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Hugging Face、[キャッシングの理解](https://huggingface.co/docs/huggingface_hub/guides/manage-cache)。既定の場所、フォルダレイアウト、`hf cache ls`、`rm`、`prune`、`xet` ディレクトリ、`CACHEDIR.TAG`。
- Hugging Face、[環境変数](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables)。`HF_HOME`、`HF_HUB_CACHE`、`HF_XET_CACHE`、`HF_ASSETS_CACHE`、`HF_TOKEN`、`HF_TOKEN_PATH`、`XDG_CACHE_HOME`。
