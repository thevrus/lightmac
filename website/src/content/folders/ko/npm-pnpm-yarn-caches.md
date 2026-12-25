---
title: "npm, pnpm, Yarn 캐시를 지워도 되나요? 경로와 명령"
description: 예. npm, pnpm, Yarn 캐시는 다운로드를 담을 뿐이므로 다음 설치가 다시 가져옵니다. 경로, 올바른 명령, _npx가 다른 이유를 소개합니다.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: 다운로드 캐시에 대해서는 예입니다. 다음 설치가 다시 가져옵니다. ~/.npm/_npx는 npx가 거기서 도구를 실행하므로 다릅니다.
comesBack: 다음 설치 때 다운로드로 돌아오므로, 사용하는 패키지마다 한 번은 네트워크가 필요합니다.
lightmac: 앱의 정리는 npm, pnpm, Yarn 다운로드 캐시를 최근에 사용한 것까지 가져갑니다. npx 도구와 Yarn Berry 전역 캐시는 본인을 기다립니다.
measured: 저희 Mac 중 한 대의 ~/.npm/_cacache에서 65 MB, pnpm 스토어에서 13 GB (v3 5.3 GB, v10 148 MB, v11 7.7 GB), 2026년 12월 측정
---

예, npm, pnpm, Yarn 캐시를 지울 수 있습니다. 관리자가 다운로드한 패키지를 담고 있으므로 최악의 결과는 다음 설치 때 다운로드입니다. 프로젝트, 그 `node_modules` 폴더, lockfile은 그 안에 없습니다. 같은 영역에서 단순 캐시가 아닌 유일한 폴더는 아래에서 다루는 `~/.npm/_npx`입니다.

## 각 패키지 관리자는 캐시를 어디에 두나요?

|| 관리자 | macOS 기본 경로 | 도구에 묻기 |
|| --- | --- | --- |
|| npm | `~/.npm/_cacache` | `npm config get cache` |
|| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
|| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

npm [문서](https://docs.npmjs.com/cli/v11/commands/npm-cache)는 POSIX 시스템에서 캐시를 `~/.npm`에 두며 데이터는 `_cacache`라는 폴더에 있다고 합니다. pnpm [스토어 설정](https://pnpm.io/settings/store)은 macOS에서 기본으로 `~/Library/pnpm/store`이며, 단 `$PNPM_HOME`이나 `$XDG_DATA_HOME`이 설정된 경우는 예외입니다. 경로가 다르면 그 변수나 `storeDir` 설정이 이유입니다. 추정하지 말고 표처럼 도구에 물어보세요.

## npm 캐시는 어떻게 비우나요?

`npm cache clean --force`를 실행하세요. npm 문서는 비우기가 "보통 불필요하다"고 부릅니다. 캐시는 자가 치유되며 손상된 데이터는 삭제되고 다시 가져오기 때문입니다. `--force` 플래그는 디스크 공간을 되찾기 위해 캐시를 비워야 하므로 필요합니다.

대신 확인하려면 `npm cache verify`를 실행하세요. 오프라인으로 작동하며 더 이상 필요 없는 데이터를 제거하고 남은 것의 무결성을 검사합니다. 저희 Mac 중 한 대에서 `~/.npm/_cacache`는 65 MB를 담고 있었으므로, 많은 사람에게는 작은 쪽입니다.

## pnpm 스토어는 어떻게 비우나요?

`pnpm store prune`을 실행하세요. 시스템의 어떤 프로젝트도 사용하지 않는 패키지를 제거합니다. pnpm [스토어 문서](https://pnpm.io/cli/store)는 정리가 프로젝트에 부작용이 없으며, 제거한 패키지는 필요할 때 다시 다운로드된다고 말합니다. 또한 pnpm은 업데이트 뒤 오래된 버전을 보관하므로, 정리하기 전까지 사용하지 않는 패키지가 쌓인다고도 말합니다.

pnpm은 [하드 링크](https://pnpm.io/symlinked-node-modules-structure)로 디스크를 절약합니다. `node_modules`의 모든 파일을 스토어의 복사본 하나에 링크합니다. 여기에는 두 가지 결과가 있습니다. 프로젝트의 `node_modules` 자체는 여분 공간을 거의 차지하지 않습니다. 그리고 어떤 프로젝트라도 여전히 링크하는 패키지는 사용하지 않는 것이 아니므로 정리가 그대로 둡니다.

저희 Mac 중 한 대에서 스토어는 13 GB였으며, 스토어 버전으로 이름 지은 폴더 세 개에 있었습니다. v3가 5.3 GB, v10이 148 MB, v11이 7.7 GB입니다. `pnpm store path`는 지금 쓰는 pnpm이 사용하는 것을 출력합니다. 오래된 버전 폴더를 설명하는 pnpm 문서는 찾지 못했으므로, 다른 둘은 정리가 증명한 안전이 아니라 확인할 잔여물로 취급하세요. 나머지와 같은 다운로드 데이터이지만, 확실한 방법은 `pnpm store path`를 쓴 뒤 옆에 무엇이 더 앉아 있는지 보는 것입니다.

## Yarn 캐시는 어떻게 비우나요?

Yarn classic에서는 `yarn cache clean`이 [전역 캐시를 비웁니다](https://classic.yarnpkg.com/en/docs/cli/cache). 다음 `yarn install`이 다시 채웁니다. `yarn cache dir`은 위치를 출력하고 `yarn cache list`는 그 안 패키지를 나열합니다. 모듈 이름을 주어 그 모듈만 정리할 수도 있습니다.

Yarn Berry에서는 명령이 다르게 동작합니다. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean)은 기본으로 프로젝트별 캐시를 제거하고, `--mirror`는 전역 미러를 대신 제거하며, `--all`은 둘 다 제거합니다. 기본 `enableGlobalCache: true`에서는 Yarn이 [캐시 파일을 프로젝트가 아니라 전역 폴더](https://yarnpkg.com/configuration/yarnrc)에 저장하며, `globalFolder`가 그곳을 설정합니다. 비운 뒤 `yarn install`을 실행하세요.

## ~/.npm/_npx가 다른 이유는 무엇인가요?

같은 의미의 다운로드 캐시가 아닙니다. `npx`는 거기에 도구를 설치하고 그 폴더에서 실행합니다. `npx`로 시작하는 MCP 서버가 한 예입니다. 하나가 실행 중인 동안 폴더를 지우면 그 도구가 모듈을 잃습니다. npm에는 자체 명령이 있습니다. `npm cache npx ls`는 항목을 나열하고, `npm cache npx rm`은 일부나 전체를 제거하며, `npm cache npx info`는 하나를 보여 줍니다. 먼저 그것을 사용하는 도구를 종료하세요.

## LightMac이 이 캐시들로 하는 일

npm 캐시(`~/.npm/_cacache`와 `_prebuilds`), pnpm 스토어와 메타데이터 캐시, pnpm `dlx` 설치, Yarn classic 캐시는 다운로드 캐시이며 앱의 정리는 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. `~/.npm/_npx`와 Yarn Berry 전역 캐시(`~/.yarn/berry/cache`)는 검토로 표시되어 본인을 기다립니다. LightMac이 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

관련: 이 캐시들이 공급하는 프로젝트 폴더는 [node_modules 페이지](/ko/folders/node-modules/)에 있고, 다른 패키지 캐시는 [Homebrew 캐시](/ko/folders/homebrew-cache/), [Gradle, Cargo, Maven](/ko/folders/gradle-cargo-maven-caches/)에 있습니다. 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- npm, [npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache). 위치, `clean --force`, `verify`, `npx` 하위 명령, 자가 치유.
- pnpm, [pnpm store](https://pnpm.io/cli/store), [스토어 설정](https://pnpm.io/settings/store). `store path`, `store prune`, 기본 `storeDir`.
- pnpm, [심링크된 node_modules 구조](https://pnpm.io/symlinked-node-modules-structure). 스토어에 대한 하드 링크.
- Yarn classic, [yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean), [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- 로컬 확인: `npm cache --help`, `du -sh`.
