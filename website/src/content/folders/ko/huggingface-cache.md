---
title: "Hugging Face 캐시를 지워도 되나요? 모델과 토큰이 사는 곳"
description: 예. ~/.cache/huggingface/hub에는 다시 다운로드할 수 있는 모델과 데이터셋이 들어 있습니다. hf cache rm으로 제거하고 위 폴더의 토큰 파일은 그대로 두세요.
date: 2026-12-18
path: ~/.cache/huggingface
safe: hub, datasets, xet에 대해서는 예이며 다음에 사용할 때 다시 다운로드됩니다. 옆의 토큰 파일에 대해서는 아니오입니다.
comesBack: 예. 라이브러리가 모델이나 데이터셋을 요청하는 다음번에 다시 다운로드합니다.
lightmac: 검토만 해당합니다. hub, datasets, xet는 나열되며 원클릭 Clean에 절대 들어가지 않고, 토큰 파일은 목록에 절대 없습니다.
measured: 저희 Mac 중 한 대에서 비어 있음, 2026년 12월 (0바이트)
---

예, Hugging Face 캐시에 있는 것을 지울 수 있습니다. `~/.cache/huggingface/hub`에는 무언가 요청하는 다음번에 다시 다운로드되는 모델과 데이터셋이 들어 있습니다. 보관할 유일한 파일은 그 위 폴더에 앉아 있는 토큰입니다.

## Hugging Face는 Mac에서 모델을 어디에 저장하나요?

기본으로 `~/.cache/huggingface/hub`에 저장합니다. Hugging Face 문서는 그 위 폴더를 `HF_HOME`이라고 부르며 토큰과 캐시를 담고 있다고 말합니다. `XDG_CACHE_HOME`이 설정되어 있고 `HF_HOME`이 아니면 홈은 `$XDG_CACHE_HOME/huggingface`가 됩니다.

|| 폴더 또는 파일 | 변수 | 담고 있는 것 |
|| --- | --- | --- |
|| `~/.cache/huggingface` | `HF_HOME` | 아래 모든 것의 부모 |
|| `hub` | `HF_HUB_CACHE` | 허브의 모델, 데이터셋, 스페이스 |
|| `datasets` | `HF_DATASETS_CACHE` | `datasets` 라이브러리가 로드한 데이터셋 |
|| `xet` | `HF_XET_CACHE` | Xet 스토리지 계층의 업로드 샤드와 스테이징 데이터 |
|| `assets` | `HF_ASSETS_CACHE` | 전처리 데이터처럼 다른 라이브러리가 캐시하는 파일 |
|| `token` | `HF_TOKEN_PATH` | 액세스 토큰 |

측정한 Mac의 캐시는 비어 있어 크기 수치가 없습니다. 모델은 보통 각각 수 GB이므로, `transformers`나 `diffusers`를 실행한 Mac에서는 이 폴더를 확인할 가치가 있습니다.

## 캐시에 무엇이 있는지 어떻게 보나요?

```
hf cache ls
```

기본으로 레포지토리별로 그룹화하고 크기와 마지막 액세스, 마지막 수정 시간을 출력합니다. `--revisions`를 더하면 모든 스냅샷을 나열합니다. 필터는 `--filter "size>1GB"`, `--filter "accessed>30d"` 같은 크기와 연령을 받습니다. `--sort size:desc`는 가장 큰 것을 먼저 둡니다.

## 일부를 안전하게 어떻게 삭제하나요?

`hf cache rm`을 사용하세요. `model/bert-base-cased` 같은 레포나 리비전 해시를 받으며, 삭제 전에 묻고, 미리 보기가 있습니다.

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

영구히 삭제하므로 휴지통 단계가 없습니다. 1년간 사용하지 않은 모든 것을 비우려면 문서에서 `ls`와 결합합니다.

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

하나의 파일, 예를 들어 GGUF 양자화 하나를 제거하려면 `hf://` 파일 URI를 넘기세요. Hugging Face는 파일이 다음에 필요할 때 다시 다운로드된다고 말합니다.

`hf cache prune`은 어떤 브랜치나 태그도 가리키지 않는 리비전, 중단된 다운로드의 남은 `.incomplete` 파일, 다른 캐시 레포가 사용하지 않는 공유 blob을 제거합니다. `--dry-run`도 받습니다.

## 캐시 폴더가 심링크로 가득한 이유는 무엇인가요?

각 레포 폴더 안에서 `snapshots`는 `blobs`의 파일을 가리키는 심링크를 담고 있습니다. 두 리비전에서 같은 파일은 한 번만 저장됩니다. 그래서 스냅샷 폴더를 손으로 지우면 blob이 남을 수 있고, `hf cache rm`이 더 나은 경로입니다. 다른 캐시 리비전이 사용하지 않을 때만 blob을 삭제합니다. Hugging Face는 백업 도구가 그 폴더를 다시 다운로드할 수 있음을 알도록 `CACHEDIR.TAG` 파일도 씁니다.

## xet 폴더를 지워도 되나요?

예. Hugging Face 안내는 Xet이 사용하는 공간을 되찾거나 캐시 문제를 디버깅하려면 `xet` 디렉터리를 통째로 제거할 수 있다고 말합니다. 업로드용 샤드와 스테이징 데이터를 담고 있으며, 다운로드한 파일은 `hub`에 남습니다. 업로드가 중단되었다면 다시 시작해야 할 수 있습니다.

## 토큰 파일을 지워도 되나요?

지울 수는 있지만 그러면 로그아웃 상태가 되고 다시 로그인하기 전까지 게이트나 비공개 모델은 다운로드되지 않습니다. LightMac은 절대 나열하지 않습니다. 파일은 `~/.cache/huggingface/token`이거나 `HF_TOKEN_PATH`가 가리키는 곳입니다. 환경에 `HF_TOKEN`이 설정되어 있으면 그 값이 파일보다 우선합니다.

## LightMac이 Hugging Face 캐시로 하는 일

`~/.cache/huggingface/hub`, `datasets`, `xet`는 검토에 있습니다. 큰 모델은 느린 다운로드이므로 크기와 함께 보여 주고 선택을 기다립니다. 원클릭 Clean의 일부가 아닙니다. 토큰 파일은 목록에 절대 없습니다. LightMac이 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. 전체 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

로컬에서 모델을 실행한다면 저장소가 여럿일 가능성이 큽니다. [Ollama](/ko/folders/ollama-models/), [LM Studio](/ko/folders/lm-studio-models/)는 각각 여기서도 가져온 모델의 자체 복사본을 보관합니다. 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Hugging Face, [캐싱 이해하기](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). 기본 위치, 폴더 레이아웃, `hf cache ls`, `rm`, `prune`, `xet` 디렉터리, `CACHEDIR.TAG`.
- Hugging Face, [환경 변수](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
