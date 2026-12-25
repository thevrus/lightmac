---
title: "오래된 프로젝트의 node_modules를 지워도 되나요? 먼저 lockfile 확인"
description: 예, 프로젝트에 lockfile이 있으면 가능합니다. npm ci나 패키지 관리자가 같은 트리를 다시 설치합니다. lockfile이 없으면 아무것도 정확히 복원할 수 없습니다.
date: 2026-12-18
path: <project>/node_modules
safe: lockfile이 옆에 있으면 예입니다. lockfile이 없으면 같은 버전을 복원할 수 없으므로 그대로 두세요.
comesBack: 다음 설치 때 lockfile에서 돌아옵니다. 패키지 관리자 캐시에 패키지가 없으면 네트워크가 필요합니다.
lightmac: 자체 화면에 나열됩니다. 원클릭 정리는 프로젝트의 어떤 파일도 90일간 바뀌지 않았고, 아무것도 프로젝트를 열어 두지 않았고, lockfile이 다시 만들 수 있을 때만 가져갑니다.
---

예, 한동안 건드리지 않은 프로젝트의 `node_modules`는 옆에 lockfile이 있는 한 지울 수 있습니다. 이 폴더에는 한 프로젝트의 설치된 종속성이 들어 있습니다. lockfile은 그 버전들이 정확히 무엇이었는지 기록합니다. `package.json`과 lockfile이 모두 있으면 설치가 같은 트리를 다시 만듭니다. lockfile이 없으면 만들지 못합니다.

## node_modules를 지워도 안전한가요?

프로젝트에 `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `yarn.lock`이 있으면 안전합니다. 소스는 `node_modules`에 없습니다. 먼저 세 가지를 확인하세요.

1. lockfile이 존재하고 상위 폴더만이 아니라 프로젝트 폴더에 있습니다.
2. `node_modules` 안의 파일을 편집하지 않았습니다. 거기서 손으로 만든 패치는 사라집니다.
3. lockfile에 커밋되지 않은 변경이 없습니다. 있으면 다음 설치가 삭제하는 트리와 맞지 않을 수 있습니다.

## node_modules를 어떻게 되돌리나요?

npm에서는 `npm ci`를 실행하세요. [문서](https://docs.npmjs.com/cli/v11/commands/npm-ci)는 기존 `package-lock.json`이나 `npm-shrinkwrap.json`이 필요하고, 이미 있는 `node_modules`를 제거하며, lockfile과 `package.json`이 일치하지 않으면 lockfile을 다시 쓰지 않고 오류로 종료한다고 말합니다. pnpm과 Yarn은 각자 lockfile을 읽고 같은 방식으로 설치합니다.

패키지는 관리자 다운로드 캐시에 있으면 거기서, 없고 네트워크에서 옵니다. 그 캐시도 비웠다면 첫 설치는 전체 다운로드입니다. 두 폴더 모두 [npm, pnpm, Yarn 캐시 페이지](/ko/folders/npm-pnpm-yarn-caches/)에 있습니다.

## Mac에서 node_modules 폴더를 어떻게 찾나요?

이 명령은 읽기만 합니다. 안으로 들어가지 않고 디렉터리 아래 모든 `node_modules` 폴더를 나열합니다.

```
find ~/Developer -name node_modules -type d -prune
```

`~/Developer`를 프로젝트가 사는 곳으로 바꾸세요. 크기를 보려면 목록을 `du`로 넘기세요.

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

이렇게 홈 폴더 전체를 스캔하면 느립니다. 코드를 두는 폴더부터 시작하세요.

## 많은 node_modules 폴더가 크기 합보다 적게 더해지는 이유는 무엇인가요?

pnpm에서는 `node_modules`의 파일이 스토어의 복사본 하나에 대한 하드 링크입니다. pnpm [문서](https://pnpm.io/symlinked-node-modules-structure)는 `node_modules` 안 모든 패키지의 모든 파일이 콘텐츠 주소 지정 스토어에 대한 하드 링크이며, 심볼릭 링크는 종속성 그래프만 만든다고 말합니다. 같은 패키지를 가진 두 프로젝트는 디스크 블록을 공유합니다. 그래서 한 pnpm 프로젝트의 `node_modules`를 지워도 조금만 확보되고, 목록의 숫자는 되돌아오는 양보다 크게 더해질 수 있습니다.

npm과 Yarn classic은 파일을 복사하므로 각 프로젝트 폴더가 자체 공간을 차지합니다. 그래서 오래된 npm 프로젝트가 큰 것입니다.

|| 경우 | 지워도 되나요? | 돌아오는 것 |
|| --- | --- | --- |
|| lockfile, 로컬 편집 없음 | 예 | 다음 설치 때 같은 버전 |
|| lockfile 없음 | 그대로 두세요 | 새 설치가 더 새 버전을 고를 수 있습니다 |
|| 커밋되지 않은 변경이 있는 lockfile | 먼저 보세요 | 편집한 lockfile이 말하는 것 |
|| pnpm 프로젝트 | 조금만 확보됩니다 | 스토어 링크, 몇 초 만에 돌아옵니다 |

## LightMac이 node_modules로 하는 일

LightMac은 종속성 폴더를 자체 화면에 자체 버튼과 함께 나열합니다. 원클릭 정리는 다음이 모두 성립할 때만 프로젝트 폴더를 가져갑니다. 프로젝트의 어떤 파일도 90일간 바뀌지 않았고, 아무것도 프로젝트를 열어 두지 않았고(편집기, 터미널, 실행 중인 `node`), lockfile이 다시 만들 수 있으며, 안에 본인 것은 아무것도 없습니다. lockfile이 없는 프로젝트는 절대 제공되지 않고, lockfile에 커밋되지 않은 변경이 있는 프로젝트는 본인을 위해 남습니다. 종속성 제거는 절대 소스를 건드리지 않습니다. LightMac이 제거한 것은 휴지통으로 가고 실행 취소로 되돌립니다. [LightMac이 정리하는 것](/ko/safety/)을 보세요.

패키지 관리자 자체 캐시는 별도이며 따로 비웁니다. [npm, pnpm, Yarn 캐시](/ko/folders/npm-pnpm-yarn-caches/)입니다. 작업하면서 채워지는 또 다른 캐시는 [Homebrew 캐시](/ko/folders/homebrew-cache/)입니다. 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). lockfile이 필요하고 기존 `node_modules`를 제거하며 불일치에서 오류를 냅니다.
- pnpm, [심링크된 node_modules 구조](https://pnpm.io/symlinked-node-modules-structure). 파일은 스토어에 대한 하드 링크입니다.
