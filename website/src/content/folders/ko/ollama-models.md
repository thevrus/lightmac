---
title: "Ollama는 Mac에서 모델을 어디에 저장하나요, 지워도 되나요?"
description: Ollama는 모델을 ~/.ollama/models에 보관합니다. ollama rm으로 제거하고 나중에 다시 받으세요. 파일을 직접 지우지 말고 OLLAMA_MODELS가 폴더를 옮깁니다.
date: 2026-12-18
path: ~/.ollama/models
safe: 다시 다운로드하는 것을 받아들인 뒤에는 예입니다. Finder가 아닌 ollama rm을 사용해 Ollama 자체 기록이 맞게 남도록 하세요.
comesBack: 예, ollama pull로 돌아옵니다. 기다림은 다운로드이며 모델은 큽니다.
lightmac: 검토만 해당합니다. 모델은 원클릭 Clean에 절대 들어가지 않습니다. 앱의 정리는 Ollama 로그와 앱 캐시를 가져갑니다.
measured: 저희 Mac 중 한 대의 ~/.ollama/models에서 46 GB, 모델 세 개가 각각 7.7 GB, 18 GB, 23 GB (2026년 12월)
---

Ollama는 Mac에서 모델을 `~/.ollama/models`에 저장합니다. 어떤 모델도 제거할 수 있습니다. `ollama pull`이 다시 다운로드하기 때문입니다. Ollama 자체 목록이 디스크와 맞게 남도록 `ollama rm`을 사용하세요.

## Ollama는 모델을 어디에 두나요?

Ollama FAQ는 macOS에서 `~/.ollama/models`를 제시합니다. 저희 Mac 중 한 대에서 그 폴더는 7.7 GB, 18 GB, 23 GB인 모델 세 개에 46 GB를 담고 있었고, `ollama list`는 모두 두 달 전에 마지막으로 수정된 것으로 보여 줬습니다. 그 안에서 `blobs`와 `manifests` 폴더를 봤습니다. blob은 해시로 이름 지은 파일이므로 Finder에서 어떤 모델이 어떤 파일을 소유하는지 알 수 없습니다.

## 모델을 어떻게 보고 제거하나요?

```
ollama list
ollama rm MODEL
```

`ollama list`는 각 모델을 크기와 수정 시점과 함께 보여 줍니다. `ollama rm` 도움말 텍스트는 "모델 제거"로 읽히며 모델 이름 하나 이상을 받으므로, `ollama rm gemma4`가 Ollama CLI 문서가 사용하는 형태입니다.

하나를 되돌리려면:

```
ollama pull MODEL
```

## blobs 폴더 안의 파일을 손으로 지워도 되나요?

지우지 마세요. blob 이름은 해시이며 manifest는 그것들을 가리킵니다. 손으로 제거한 파일은 `ollama list`에는 여전히 나타나지만 실행에 실패하는 모델을 남길 수 있습니다. `ollama rm`은 자신이 소유한 것을 아는 Ollama를 통해 모델을 제거합니다. 모델 간 blob 공유 방식에 대한 Ollama 문서는 찾지 못했으므로 그 세부 사항은 빼고 이것만 말합니다. 명령을 사용하세요.

## 모델을 다른 드라이브로 어떻게 옮기나요?

원하는 폴더로 `OLLAMA_MODELS`를 설정하세요. Ollama FAQ는 Ollama를 macOS 앱으로 실행한다면 환경 변수를 `launchctl`로 설정한 뒤 앱을 다시 시작하라고 말합니다.

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

새 위치는 비어 시작하므로 모델을 새 폴더로 복사하거나 다시 받으세요. 옮긴 뒤에는 옛 `~/.ollama/models`가 비울 폴더입니다.

## 드물게 쓰는 모델을 제거할 가치가 있나요?

보통 예이며, 공간이 부족하다면 더욱 그렇습니다. 그 Mac에서는 모델 세 개가 46 GB를 차지했고 각각 알려진 크기의 다운로드 하나 거리에 있습니다. 지난주에 연 모델이 제거할 것이 아닙니다. 두 달 전 모델로 그 이후 실행하지 않은 것이 제거할 것입니다.

|| 무엇 | 어디 | 돌아오나요 |
|| --- | --- | --- |
|| 모델 | `~/.ollama/models` | `ollama pull MODEL`, 전체 다운로드 |
|| 로그 | `~/.ollama/logs` | Ollama가 실행되면서 다시 쓰임 |
|| 앱 캐시 | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | 앱이 다시 만듦 |

## LightMac이 Ollama로 하는 일

모델은 검토에 있습니다. 크고 캐시가 아니므로 LightMac은 보여 주고 선택을 기다립니다. `~/.ollama/logs`의 Ollama 로그는 잡동사니이며 원클릭 Clean에 갑니다. 앱의 정리는 `~/Library/Caches/com.electron.ollama`와 `~/Library/Caches/ollama`의 앱 캐시를 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. LightMac이 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. 전체 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

다른 로컬 모델 폴더도 같은 방식으로 작동합니다. [LM Studio 모델](/ko/folders/lm-studio-models/), [Hugging Face 캐시](/ko/folders/huggingface-cache/) 모두 본인을 기다립니다. Docker 모델 러너도 사용한다면 [Docker.raw](/ko/folders/docker-raw/)를 보세요. 모든 개발자 폴더의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Ollama, [FAQ](https://docs.ollama.com/faq). macOS 모델 위치, `OLLAMA_MODELS`, Mac 앱용 `launchctl` 변수 설정.
- Ollama, [CLI 참조](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- 로컬 실행한 `ollama --help`, `ollama rm --help`. 명령 목록과 `rm` 사용법 줄.
