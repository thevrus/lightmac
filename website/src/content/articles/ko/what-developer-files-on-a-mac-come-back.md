---
title: "Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것"
description: DerivedData, 시뮬레이터, node_modules, Docker 이미지는 대부분 돌아옵니다. 아카이브, 볼륨, 없는 lockfile은 돌아오지 않습니다. 각각의 기다림을 소개합니다.
date: 2026-12-10
updated: 2026-12-18
---

Mac의 큰 개발자 폴더 중 대부분은 돌아옵니다. 유용한 질문은 얼마나 기다려야 하는지, 그리고 어떤 폴더가 캐시가 아닌지입니다. DerivedData는 다음 컴파일 때 다시 빌드됩니다. `node_modules` 트리는 lockfile에서 돌아옵니다. Xcode 아카이브는 돌아오지 않습니다. Docker 볼륨도, lockfile이 없는 프로젝트도 마찬가지입니다.

## Xcode DerivedData를 지워도 되나요?

예. `~/Library/Developer/Xcode/DerivedData`는 빌드 출력입니다. 컴파일된 제품, 인덱스, 로그, 패키지 체크아웃이 들어 있습니다. 소스, git 기록, 아카이브는 그 안에 없습니다.

Xcode 27은 Derived Data 삭제 메뉴 항목을 추가했습니다. [WWDC26 Xcode lab](https://developer.apple.com/videos/play/wwdc2026/8013/)에서 한 시청자가 수년간 폴더를 수동으로 지운 뒤에 이 기능에 감사 인사를 전했습니다. Xcode 팀의 답이 기억할 만합니다. 디스크가 다 닳는 것도 그럴 만한 이유이며, 멈춘 빌드도 마찬가지입니다. 하지만 그러지 않아야 한다고도 생각한다고 말했습니다. 지우는 것은 종종 본인 또는 그들의 버그에 대한 우회책이며, 같은 실패가 돌아오면 습관으로 만들기보다 보고를 보내야 합니다.

열어 둔 프로젝트에는 그 메뉴를 사용하세요. 대신 Finder에서 폴더를 비운다면 먼저 Xcode를 종료하세요. 각 프로젝트의 다음 빌드는 전체 빌드이며 인덱싱이 처음부터 시작됩니다. 비용은 전부입니다.

프로젝트 자체가 사라졌다면 다시 빌드할 것이 없습니다. LightMac은 그 이유로 그 DerivedData 폴더를 잡동사니로 취급합니다. 프로젝트가 여전히 디스크에 있는 폴더가 기다림이 있는 경우입니다.

## iOS DeviceSupport와 Xcode 아카이브를 지워도 되나요?

DeviceSupport는 예, 아카이브는 아니오입니다. `~/Library/Developer/Xcode/iOS DeviceSupport`(옆의 watchOS 폴더도 마찬가지)는 연결한 기기들의 디버그 심볼을 담고 있습니다. 같은 기기를 다시 연결하면 Xcode가 다시 복사합니다. 그것은 잃은 파일이 아니라 기다림입니다.

아카이브는 같은 영역의 다른 폴더이며 캐시가 아닙니다. 아카이브는 내보냈거나 업로드한 빌드입니다. LightMac이 그 행에 단 메모는 "배포한 빌드입니다. 디버깅에 필요할 수 있는 것은 보관하세요."입니다. 그 빌드의 심볼이 다시 필요 없을 것이 확실할 때만 버리세요. 아무것도 그것을 다시 만들지 않습니다.

## iOS 시뮬레이터를 지워도 되나요?

더 이상 부팅할 수 없는 것만 해당하며, 다른 것들은 무엇이 있는지 알 때만 지우세요. `~/Library/Developer/CoreSimulator/Devices` 아래 시뮬레이터 기기에는 넣은 앱과 데이터가 들어 있습니다. 캐시보다는 휴대전화에 가깝습니다. LightMac은 여전히 부팅할 수 있는 시뮬레이터를 본인이 선택하도록 남겨 둡니다. simctl이 사용할 수 없음으로 보고하고 런타임이 설치되어 있지 않은 것은 영원히 부팅할 수 없습니다. 그것 하나는 cold로 취급해도 안전합니다.

런타임 자체는 큽니다. 더 이상 부팅하지 않는 것은 Xcode에서, 또는 `simctl`로 런타임 하나씩 제거하세요. CoreSimulator 폴더를 휴지통으로 끌지 마세요. 설치된 것을 나열하는 것은 읽기만 합니다.

```
xcrun simctl runtime list
```

## node_modules를 지워도 되나요?

프로젝트에 lockfile이 있으면 예입니다. `node_modules` 폴더는 한 프로젝트의 설치된 종속성입니다. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/)는 `package-lock.json`(또는 `npm-shrinkwrap.json`)이 필요하며, 기존 `node_modules` 내용을 제거하고 lockfile이 말하는 그대로 설치합니다. 새 lockfile은 쓰지 않습니다. Yarn, pnpm, Bun은 각자 lockfile이 있고 같은 일을 합니다. 기다림은 설치이며, 패키지가 이미 캐시에 없을 때는 네트워크가 필요합니다.

프로젝트 옆에 lockfile이 없으면 아무것도 그 트리를 원래대로 되돌릴 수 없습니다. LightMac은 그 폴더를 제공하지 않습니다. lockfile에 커밋되지 않은 변경이 있는 프로젝트도 본인을 위해 남습니다. 종속성 목록은 자체 화면에 자체 버튼과 함께 있습니다. 원클릭 정리는 어떤 파일도 90일간 바뀌지 않았고 아무것도 열어 두지 않은 프로젝트의 폴더만 가져갑니다. 자세한 내용은 [오래된 프로젝트의 node_modules를 지워도 되나요?](/ko/folders/node-modules/)에 있습니다.

패키지 관리자의 다운로드 캐시는 다른 폴더입니다. npm 캐시, Yarn 캐시, pnpm 스토어입니다. 다음 설치가 다시 채웁니다. 캐시를 지워도 프로젝트의 `node_modules`는 지워지지 않고, `node_modules`를 지워도 캐시는 비워지지 않습니다. 한 트리의 복사본 열 개가 디스크 블록을 공유할 수도 있으므로, 그 크기를 더한 헤드라인은 되돌아오는 공간이 아닙니다.

## 데이터를 잃지 않고 Docker 공간을 어떻게 확보하나요?

이미지와 빌드 캐시는 다음에 받을 때나 빌드할 때 돌아옵니다. 볼륨은 돌아오지 않습니다. Docker 안에 만든 데이터베이스와 다른 데이터를 담고 있습니다. `docker system df`는 회수 가능 공간을 보여 줍니다. `docker system prune`은 중지된 컨테이너, 사용하지 않는 네트워크, 매달린 이미지, 빌드 캐시를 제거하며 먼저 묻습니다. 볼륨은 그 명령에서 빼세요.

디스크 이미지 파일 `Docker.raw`는 이 중 하나가 아닙니다. Finder는 사용하는 바이트가 아니라 최대 크기를 보여 줄 수 있으며, 삭제하면 모든 이미지와 컨테이너가 사라집니다. 그 구분은 [파일을 삭제한 뒤에도 Mac 저장 공간이 가득 찬 것처럼 보이는 이유](/ko/articles/why-mac-storage-numbers-disagree/)에 있습니다. 끝나면 Docker를 종료하는 것이 속도 문제이며, [Mac이 느린 이유](/ko/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)에 설명되어 있습니다.

## Ollama는 모델을 어디에 저장하나요, 지워도 되나요?

[Ollama는 Mac에서 모델을 `~/.ollama/models`에 저장합니다.](https://docs.ollama.com/faq) 단, `OLLAMA_MODELS`가 다른 곳을 가리키지 않는 한 그렇습니다. `ollama ls`는 모델을 나열합니다. `ollama rm`은 모델을 제거합니다. 폴더 안의 파일을 직접 지우는 대신 그것을 사용하세요. 모델은 `ollama pull`로 돌아옵니다. 크고, 로그는 아닙니다. LightMac은 원클릭 정리에 넣지 않습니다.

Hugging Face는 기본으로 허브 캐시를 `~/.cache/huggingface/hub`에 둡니다. 그 위 폴더 `~/.cache/huggingface`는 `HF_HOME`이며, [Hugging Face는 그 폴더가 토큰과 캐시를 담고 있다고 말합니다.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) 토큰 파일은 `~/.cache/huggingface/token`입니다. 모델은 허브 캐시에서, 또는 `hf cache rm`으로 삭제하세요. 토큰 파일은 그대로 두세요.

## 기다림을 한 표로

|| 무엇 | 돌아오나요? | 기다림 |
|| --- | --- | --- |
|| DerivedData, 프로젝트가 여전히 디스크에 있음 | 예, 다음 빌드 때 | 전체 빌드와 새 인덱스 |
|| DerivedData, 프로젝트가 사라짐 | 다시 빌드할 것 없음 | 없음 |
|| 기기 지원 심볼 | 예, 해당 기기를 다음에 연결할 때 | Xcode가 만드는 복사본 |
|| 아카이브 | 아니오 | 디버깅이 필요할 수 있는 빌드는 보관하세요 |
|| 여전히 부팅할 수 있는 시뮬레이터 | 그 위 데이터는 본인 것입니다 | 본인의 결정 |
|| 런타임이 사라진 시뮬레이터 | 해당 런타임을 다시 설치할 때만 | 수 GB 다운로드 |
|| lockfile이 있는 `node_modules` | 예 | `npm ci`, 또는 Yarn, pnpm, Bun용 동등한 명령 |
|| lockfile이 없는 `node_modules` | 아니오 | 그대로 두세요 |
|| npm, Yarn, pnpm 캐시 | 예, 다음 설치 때 | 다운로드 |
|| Docker 이미지와 빌드 캐시 | 예, 다음에 받을 때나 빌드할 때 | 다운로드 또는 빌드 |
|| Docker 볼륨 | 아니오 | 그대로 두세요 |
|| Ollama 또는 Hugging Face 모델 | 예, 다운로드 | 종종 긴 다운로드. Hugging Face 토큰은 남습니다 |

각 폴더에는 정확한 경로, 명령, LightMac이 하는 일과 함께 자체 페이지가 [폴더](/ko/folders/)에 있습니다.

행에 폴더가 돌아오지 않는다고 적혀 있으면 원클릭 정리에 속하지 않습니다. 캐시 옆에 앉아 있어도 클리너가 거부해야 하는 파일은 [Mac 클리너가 절대 지우면 안 되는 것](/ko/articles/what-a-mac-cleaner-must-never-delete/)에 있습니다.

## 출처

- Apple, [Xcode 팁과 요령 그룹 랩](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26 세션 8013. Derived Data 삭제 메뉴와 Xcode 팀이 그것을 필요로 하지 않기를 바라는 이유.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). lockfile이 필요하고 기존 `node_modules` 내용을 제거하며 lockfile을 다시 쓰지 않습니다.
- Ollama, [FAQ: 모델이 저장되는 위치](https://docs.ollama.com/faq). macOS에서는 `~/.ollama/models`.
- Hugging Face, [환경 변수](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`은 토큰과 캐시를 담고 있습니다. 기본값 `~/.cache/huggingface`.
- Docker Docs, [Mac용 Docker Desktop FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). `docker system prune`이 제거하는 것, 디스크 이미지 삭제가 파괴하는 것.
