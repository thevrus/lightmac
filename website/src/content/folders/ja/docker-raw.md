---
title: "Docker.raw を削除できますか？大きく見えて縮まない理由"
description: いいえ。Docker.raw は Docker Desktop のディスクイメージ全体であり、それを削除するとすべてのイメージ、コンテナ、ボリュームが失われます。Finder は最大サイズを示し、使用量ではありません。
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: いいえ。Docker Desktop のすべてのイメージ、コンテナ、ボリュームが入っています。代わりに Docker 内から prune します。
comesBack: イメージとビルドキャッシュは pull または build で戻ってきます。ボリュームとコンテナ内で作成したものは戻ってきません。
lightmac: Review のみで、Clean の一部ではありません。LightMac は Docker.raw やボリュームを削除しません。対象を絞った prune コマンドを 2 件実行できます。
---

いいえ、Docker.raw を削除しないでください。Mac では、Docker Desktop は Linux コンテナとイメージを 1 つの大きなディスクイメージファイルに保持し、そのファイルが Docker のストレージ全体です。それを削除すると、すべてのイメージ、コンテナ、ボリュームが一緒に消えます。領域が欲しい場合は、Docker 内から prune し、先にファイルの実際のサイズを読みます。

## Mac で Docker.raw はどこにありますか？

Docker の Mac FAQ では、`~/Library/Containers/com.docker.docker/Data/vms/0/data` がフォルダで、その中に `Docker.raw` があるとされています。現在の場所は Settings の VM resources に表示され、Disk image location と Apply でそこから変更できます。Docker は、Docker Desktop がそのファイルを見失う可能性があるため、Finder でファイルを移動することに注意を促しています。

ディスクイメージの場所が変更されていれば、Mac でのパスは異なります。そのため Finder で探す前に Settings を確認します。測定した Mac には Docker がインストールされていないため、このページには独自のサイズ測定はありません。

## Finder が巨大な Docker.raw を表示するのはなぜですか？

Finder や他の多くのツールは、ファイルが使用している領域ではなく、その最大サイズを報告します。ディスクイメージは使うにつれて大きくなります。Docker 自身の例は、最大 64 GB に対してディスク上で約 2.3 GB 使用するファイルです。Finder が 64 GB と呼ぶ Docker.raw が、実際にはそのごく一部しか使っていない場合があります。

実際の数値を見るには、データフォルダでこれを実行します。

```
ls -klsh Docker.raw
```

最初の数値は実際に使用中のブロックです。イメージの中身については `docker system df -v` を使います。

## prune 後もファイルが縮まないのはなぜですか？

prune は Linux ディスク内で領域を空け、その後 Docker はその領域を Mac へ返さなければなりません。Docker の FAQ によれば、イメージの削除は領域を空けますが、実行中コンテナ内でファイルを削除しても領域は自動では空かず、ホストがその変化を示すまで数分かかることがあると書かれています。

Docker に領域の返却を求めるには、FAQ に次のコマンドが示されています。

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

結果は Finder の最大サイズの数値ではなく、`ls -klsh Docker.raw` で確認します。

## docker system prune は何を削除しますか？

既定では、停止したコンテナ、コンテナが使っていないネットワーク、宙に浮いたイメージ、未使用のビルドキャッシュを削除します。最初に確認を求めます。フラグを追加しない限り、ボリュームは保持されます。

| コマンド | 削除するもの |
| --- | --- |
| `docker system df` | 何も削除しません。イメージ、コンテナ、ボリューム、ビルドキャッシュの使用領域を示します |
| `docker image prune` | 宙に浮いたイメージのみ。`-a` でコンテナが使っていないすべてのイメージを追加 |
| `docker builder prune` | ビルドキャッシュ。`--filter until=168h` で 1 週間より古いキャッシュに制限 |
| `docker system prune` | 停止したコンテナ、未使用ネットワーク、宙に浮いたイメージ、ビルドキャッシュ |
| `docker system prune --volumes` | 上記に加え、コンテナが使っていない匿名ボリューム |

ボリュームにはデータベースやその他のデータが入っているため、各ボリュームの中身を知らない限り対象から外します。先に `docker volume ls` で一覧表示します。Docker は、重要なデータが誤って削除されないよう、既定の prune からボリュームを外しています。

## Docker.raw を恒久的に小さくするにはどうしますか？

Settings の VM resources でディスクイメージサイズを下げると、新しい最大値が設定されます。Docker の FAQ はそのコストを明確にしています。最大値を下げると現在のディスクイメージが削除され、すべてのコンテナとイメージが失われます。必要なものがあれば先にバックアップし、気になるボリュームデータをエクスポートします。

そのため順番は、`docker system df` を実行し、回収可能なものを prune し、reclaim コマンドを実行し、実際のサイズを確認することです。リサイズは、Docker を空から開始することを受け入れる場合にのみ行います。

## LightMac が Docker で行うこと

Docker は review にあり、ワンクリック Clean の一部ではありません。LightMac の Developer > Docker 画面では、`docker system df` から読み取った Docker 自身の prune で空く量が示されます。1 つのボタンで正確に `docker builder prune -f --filter until=168h` と `docker image prune -f` を実行し、それ以外は何もしません。最初に確認を求めます。その prune は Docker 自身のもので完全削除であり、ゴミ箱も Undo もないためです。Docker.raw やボリュームは削除しません。

OrbStack、Colima、Lima、Tart、minikube、Podman のディスクイメージは保護され、削除されません。アプリの Clean は `~/.docker/buildx/cache` の Buildx ローカルキャッシュを、最近使ったものも含めて取ります。`clm` コマンドは 3 日間未使用になるまで待ちます。`~/.docker/models` の Docker Model Runner モデルは review で待ちます。`docker model pull` で再取得できるためです。LightMac が自ら削除するファイルはゴミ箱へ移動し、Undo で戻します。全文は[LightMac がクリーニングするもの](/ja/safety/)にあります。

Docker のデータは大きな保管場所の 1 つにすぎません。[Ollama モデル](/ja/folders/ollama-models/)と[Hugging Face のダウンロード](/ja/folders/huggingface-cache/)も再ダウンロードでのみ戻ってきて、[Homebrew のキャッシュ](/ja/folders/homebrew-cache/)は安価なほうです。それぞれの待ち時間は[Mac の開発ファイル：削除できるものと戻ってくるもの](/ja/articles/what-developer-files-on-a-mac-come-back/)にあります。

## 出典

- Docker、[Docker Desktop for Mac に関するよくある質問](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)。ディスクイメージパス、最大サイズと実際のサイズの違い、reclaim コマンド、リサイズ。
- Docker、[docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/)。削除するものと `--volumes`。
- Docker、[未使用の Docker オブジェクトを prune する](https://docs.docker.com/engine/manage-resources/pruning/)。イメージ、コンテナ、ボリューム、ビルドキャッシュの prune と `until` フィルター。
- Docker、[docker system df](https://docs.docker.com/reference/cli/docker/system/df/)。詳細は `-v`。
- Docker、[Docker Desktop の設定](https://docs.docker.com/desktop/settings-and-maintenance/settings/)。ディスクイメージの場所とディスク使用量の上限。
