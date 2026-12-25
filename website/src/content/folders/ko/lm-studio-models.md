---
title: "LM Studio는 모델을 어디에 저장하나요, 지워도 되나요?"
description: 예. LM Studio는 모델을 ~/.lmstudio/models에 보관하며 게시자와 모델마다 폴더가 하나씩 있습니다. lms get으로 다시 다운로드하고 My Models에서 폴더를 바꾸세요.
date: 2026-12-18
path: ~/.lmstudio/models
safe: 다시 다운로드하는 것을 받아들인 뒤에는 예입니다. My Models에서 모델을 제거하거나 폴더를 삭제하세요.
comesBack: 예, lms get이나 앱 내 다운로드로 돌아옵니다. 기다림은 다운로드입니다.
lightmac: 검토만 해당합니다. 모델은 원클릭 Clean에 절대 들어가지 않습니다. 앱의 정리는 서버 로그와 앱 캐시를 가져갑니다.
measured: 저희 Mac 중 한 대에서 비어 있음, 2026년 12월 (8 KB)
---

LM Studio는 다운로드한 모델을 `~/.lmstudio/models`에 보관하며, 예, 지울 수 있습니다. 각각 앱에서, 또는 `lms get`으로 다시 다운로드됩니다. 크므로 실제 비용은 기다림이며, 공간이 부족하면 폴더를 확인할 가치가 있습니다.

## LM Studio 모델 폴더는 어디에 있나요?

LM Studio 가져오기 안내는 레이아웃을 `~/.lmstudio/models/`, 그다음 게시자 폴더, 모델 폴더, 그 안에 모델 파일로 보여 줍니다. 예시는 `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`입니다. 그 레이아웃은 Hugging Face 모델 이름 방식을 따릅니다.

LM Studio 문서는 기본 경로를 규칙으로 밝히지 않으므로, 복사본이 사용하는 폴더는 My Models 탭에서 확인하세요. 그 탭이 폴더를 바꾸는 곳이기도 합니다. 측정한 Mac에서는 `~/.lmstudio/models`가 8 KB였고 비어 있어 크기 수치가 없습니다.

LightMac은 두 번째 위치인 `~/.cache/lm-studio/models`도 봅니다. 그 경로는 LightMac 세부 사항이며 LM Studio 문서에서 온 것이 아닙니다.

## 디스크의 모델을 어떻게 나열하나요?

```
lms ls
```

LM Studio CLI 문서는 그것을 크기, 아키텍처, 파라미터와 함께 기계에 다운로드한 모델을 나열하는 것으로 설명합니다. `lms ls --detailed`는 모델마다 더 많이 보여 주고, `--llm`과 `--embedding`은 종류별로 필터링하며, `--json`은 스크립트용입니다.

## 모델을 어떻게 다시 다운로드하나요?

```
lms get <model>
```

문서는 `lms get`을 검색과 다운로드로 설명합니다. `@`와 양자화를 더해 하나를 고르세요. 예를 들어 `llama-3.1-8b@q4_k_m`입니다. `--gguf`와 `--mlx`는 선택을 한 형식으로 제한합니다. 모델 이름이 없으면 직원이 고른 추천을 보여 줍니다.

## 모델을 어떻게 삭제하나요?

앱에서 삭제하거나 모델 디렉터리 아래 폴더를 제거하세요. LM Studio CLI 문서의 로컬 모델 목록이 chat, get, import, load, ls, ps를 다루므로 모델 제거용 `lms` 명령은 찾지 못했습니다. 그래서 하나를 가리킬 수 없습니다.

## 모델 디렉터리를 어떻게 바꾸나요?

LM Studio 다운로드 안내는 My Models 탭에서 모델 디렉터리를 바꾼다고 말합니다. 기존 게시자 폴더를 같은 레이아웃으로 새 디렉터리로 옮기거나 다시 다운로드하세요. `lms ls`는 거기서 설정한 폴더를 읽습니다.

## LM Studio는 또 무엇을 쓰나요?

|| 무엇 | 어디 | 돌아오나요 |
|| --- | --- | --- |
|| 모델 | `~/.lmstudio/models` | 다시 다운로드 |
|| 서버 로그 | `~/.lmstudio/server-logs` | 서버가 실행되면서 쓰임 |
|| 앱 캐시 | `~/Library/Caches`에 있음 | 앱이 다시 만듦 |

채팅은 LM Studio 채팅 문서에 따르면 다른 폴더인 `~/.lmstudio/conversations`에 있습니다. 본인 데이터이며 캐시가 아닙니다.

## LightMac이 LM Studio로 하는 일

`~/.lmstudio/models`와 `~/.cache/lm-studio/models`의 모델은 검토에 있습니다. 각각 큰 다운로드이므로 LightMac은 보여 주고 기다립니다. `~/.lmstudio/server-logs`의 서버 로그는 잡동사니이며 원클릭 Clean에 가고, 앱의 정리는 앱 캐시를 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. LightMac이 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. 전체 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

다른 곳에서도 가져온 모델은 공간을 두 번 차지합니다. [Ollama 모델](/ko/folders/ollama-models/), [Hugging Face 캐시](/ko/folders/huggingface-cache/)를 보세요. 각 개발자 폴더의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- LM Studio, [모델 가져오기](https://lmstudio.ai/docs/app/advanced/import-model). `~/.lmstudio/models/` 레이아웃.
- LM Studio, [LLM 다운로드하기](https://lmstudio.ai/docs/app/basics/download-model). My Models에서 모델 디렉터리 변경하기.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get), [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). 플래그와 사용법.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). `lms` 명령 목록.
- LM Studio, [채팅](https://lmstudio.ai/docs/app/basics/chat). 대화 폴더.
