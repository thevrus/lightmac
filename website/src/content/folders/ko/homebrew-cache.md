---
title: "Homebrew 캐시를 지워도 되나요? brew cleanup과 위치"
description: 예. ~/Library/Caches/Homebrew에는 다운로드만 들어 있습니다. brew cleanup을 실행하고, 비우려면 --prune=all을 더하고, 먼저 -n으로 삭제될 것을 확인하세요.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: 예. 다운로드한 bottle, cask, 메타데이터를 담고 있습니다. 설치된 소프트웨어는 다른 곳에 있습니다.
comesBack: 다음에 파일이 제거된 패키지를 다시 설치하거나 업그레이드할 때 다운로드로 돌아옵니다.
lightmac: 앱의 정리는 Homebrew 다운로드(downloads와 Cask)를 최근에 사용한 것까지 가져갑니다.
measured: 저희 Mac 중 한 대의 ~/Library/Caches/Homebrew에서 2.7 GB, 그중 downloads가 2.3 GB, 2026년 12월 측정
---

예, Homebrew 캐시를 지울 수 있습니다. `~/Library/Caches/Homebrew`에는 Homebrew가 다운로드한 파일이 들어 있으므로, 제거하면 나중에 그 패키지를 다시 설치할 때 다운로드가 발생합니다. 설치한 formula와 cask는 이 폴더가 아니라 Homebrew prefix에 있습니다. 비우는 가장 안전한 방법은 Homebrew 자체의 `brew cleanup`입니다.

## Homebrew 캐시는 어디에 있나요?

Homebrew에 물어보세요.

```
brew --cache
```

macOS 기본값은 `~/Library/Caches/Homebrew`입니다. [Homebrew manpage](https://docs.brew.sh/Manpage)는 `$HOMEBREW_CACHE`가 그것을 설정한다고 말합니다("이 디렉터리를 다운로드 캐시로 사용"). 그래서 다른 답이 나오면 그 변수가 설정된 것입니다. 저희 Mac 중 한 대에서 폴더는 2.7 GB였고, 그중 2.3 GB가 `downloads`에 있었습니다.

## brew cleanup은 무엇을 제거하나요?

`brew help cleanup`에 따르면 모든 formula와 cask의 오래된 lock 파일과 오래된 다운로드를 제거하고, 설치된 formula의 오래된 버전을 제거합니다. 뒤에 이름을 붙이면 해당 패키지에 대해서만 그렇게 합니다. 120일보다 오래된 다운로드도 제거합니다. 그 한계는 `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`로 바꿀 수 있습니다.

일반 `brew cleanup`은 고의로 보수적입니다. 최근 다운로드이거나 설치된 버전용 다운로드는 남을 수 있습니다.

## 가장 많은 공간을 확보하려면 어떻게 하나요?

옵션을 이 순서로 사용하세요.

|| 명령 | 하는 일 |
|| --- | --- |
|| `brew cleanup -n` | 드라이 런입니다. 제거될 것을 보여 주고 아무것도 제거하지 않습니다. |
|| `brew cleanup` | 위에 설명한 표준 정리입니다. |
|| `brew cleanup --prune=all` | 모든 캐시 파일을 제거합니다. `--prune=<days>`는 그 일수보다 오래된 것을 제거합니다. |
|| `brew cleanup -s` | 최신 버전용 다운로드를 포함해 캐시를 문질러 비웁니다. 설치된 formula와 cask용 다운로드는 여전히 보관됩니다. |
|| `brew cleanup --prune-prefix` | prefix의 심링크와 디렉터리만 정리하고 다른 파일은 제거하지 않습니다. |

먼저 `brew cleanup -n`을 실행하세요. `-n`은 `--dry-run`의 줄임말이며, 여기서 유일하게 잃을 것이 없는 명령입니다.

폴더 전체를 없애려면 같은 도움말 텍스트가 `rm -rf "$(brew --cache)"`를 제시합니다. 휴지통을 건너뛰므로, 위의 일반 명령들이 더 적은 위험으로 일을 해냅니다.

## Homebrew는 스스로 정리하나요?

부분적으로 그렇습니다. `brew install`, `brew upgrade`, `brew reinstall` 뒤에 Homebrew는 `$HOMEBREW_NO_INSTALL_CLEANUP`이 설정되어 있지 않는 한 닿은 패키지에 대해 정리를 실행합니다. `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`의 날짜(기본 30)에 전체 정리도 실행됩니다. 그 실행들이 설치와 업그레이드에 묶여 있으므로 `brew`를 드물게 쓰는 Mac은 오래된 다운로드를 오래 남겨 둡니다. 캐시가 몇 기가바이트에 이르는 방식입니다.

## 지우고 다시 설치하면 어떻게 되나요?

깨지는 것은 없습니다. Homebrew가 bottle이나 cask 파일을 다시 다운로드합니다. 다운로드 시간을 치릅니다.

## LightMac이 Homebrew 캐시로 하는 일

LightMac은 `~/Library/Caches/Homebrew/downloads`와 `Cask` 폴더를 다시 가져올 수 있는 다운로드로 취급하며, 앱의 정리는 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. 정리는 절대 `brew install`, `uninstall`, `upgrade`를 실행하지 않습니다. 정리할 수 있는 것은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

다른 패키지 캐시는 자체 페이지에 있습니다. [npm, pnpm, Yarn](/ko/folders/npm-pnpm-yarn-caches/), [Gradle, Cargo, Maven](/ko/folders/gradle-cargo-maven-caches/)입니다. 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). `brew cleanup` 옵션, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- 로컬 확인: `brew help cleanup`, `brew --cache`, `du -sh`.
