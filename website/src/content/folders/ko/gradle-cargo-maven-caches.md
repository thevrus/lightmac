---
title: "~/.gradle, ~/.cargo, ~/.m2를 지워도 되나요? 각각 무엇이 들어 있나요"
description: 대부분 예입니다. Gradle, Cargo, Maven 다운로드 캐시는 다음 빌드 때 다시 만들어지지만 ~/.cargo/bin에는 설치한 도구가 들어 있습니다. 각 폴더가 무엇인지 소개합니다.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: 그 안의 캐시는 예입니다. ~/.cargo/bin은 아니며, ~/.m2/settings.xml이나 Gradle init 스크립트 같은 설정 파일도 아닙니다.
comesBack: 종속성은 다음 빌드 때 다시 다운로드되므로 이후 첫 빌드는 느리고 네트워크가 필요합니다.
lightmac: 앱의 정리는 Gradle, Maven, Cargo 캐시를 최근에 사용한 것까지 가져갑니다. 공유 CARGO_TARGET_DIR은 항상 본인 결정입니다.
---

대부분 예입니다. `~/.gradle`, `~/.cargo`, `~/.m2`는 각각 빌드 도구가 다음 빌드 때 다시 채우는 다운로드 캐시를 담고 있습니다. 각각 캐시가 아닌 것도 담고 있습니다. Cargo의 `bin` 폴더에는 설치한 프로그램이 있고, Maven의 `settings.xml`과 Gradle의 init 스크립트는 설정입니다. 디렉터리 전체가 아니라 캐시 폴더를 삭제하세요.

## ~/.gradle에는 무엇이 있나요?

이것은 Gradle 사용자 홈이며, [Gradle 문서](https://docs.gradle.org/current/userguide/directory_layout.html)는 `GRADLE_USER_HOME`이 그것을 옮길 수 있다고 말합니다. 들어 있는 것은 다음과 같습니다.

|| 폴더 | 무엇인가 |
|| --- | --- |
|| `caches` | 다운로드한 종속성과 다른 캐시 |
|| `wrapper/dists` | 프로젝트 래퍼가 다운로드한 Gradle 버전 |
|| `jdks` | 툴체인을 위해 다운로드한 JDK |
|| `daemon` | 데몬 레지스트리와 로그 |
|| `init.d` | 전역 init 스크립트입니다. 보관하세요. |
|| `gradle.properties` | 자격 증명이 흔히 들어 있는 전역 설정입니다. 보관하세요. |

Gradle은 이미 정리를 합니다. 문서에 따르면 사용하지 않는 릴리스된 래퍼 버전은 30일간, 스냅샷 버전은 7일간 보관되며, 종속성 캐시는 30일 넘게 사용하지 않은 아티팩트를 버립니다. 정리는 데몬이 멈출 때 백그라운드에서 실행되며 최대 하루에 한 번입니다. 보존 기간은 `cache-settings.init.gradle.kts` 같은 `init.d` 아래 init 스크립트에서 바꾸며, `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)` 같은 설정이 있고 `cleanup = Cleanup.DISABLED`는 그것을 끕니다. Gradle은 캐시 정리는 init 스크립트로만 설정할 수 있다고 말합니다. 수동으로 비운 뒤 `--offline`으로 실행한 빌드는 모듈이 캐시에 없으면 실패합니다.

## ~/.cargo에는 무엇이 있나요?

Cargo의 [홈 폴더](https://doc.rust-lang.org/cargo/guide/cargo-home.html)는 다음을 담고 있습니다.

|| 폴더 | 무엇인가 |
|| --- | --- |
|| `bin` | `cargo install`이나 `rustup`으로 설치한 프로그램입니다. 캐시가 아닙니다. |
|| `config.toml`, `credentials.toml` | Cargo 설정과 레지스트리 토큰입니다. 보관하세요. |
|| `registry/index` | 레지스트리 크레이트의 메타데이터 |
|| `registry/cache` | 다운로드한 `.crate` 아카이브 |
|| `registry/src` | 압축을 푼 그 아카이브 |
|| `git/db`, `git/checkouts` | Git 종속성 |

Cargo 책은 캐시의 어떤 부분이라도 이론적으로 제거할 수 있으며 Cargo가 아카이브를 압축 해제하거나, 레포를 체크아웃하거나, 다시 다운로드해 소스를 복원한다고 말합니다. Cargo도 스스로 정리합니다. 전역 캐시 사용을 추적해 3개월간 사용하지 않은 다운로드 파일과, 1개월 뒤 네트워크 없이 재생성할 수 있는 파일을 삭제합니다. 그 검사는 기본으로 하루에 최대 한 번 실행되며 `cache.auto-clean-frequency`(또는 `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`)가 바꿉니다. 오프라인으로는 실행되지 않습니다. 프로젝트 `target` 폴더의 빌드 출력은 추적 대상이 아닙니다. `cargo clean`이 그것을 제거하고, `cargo clean -n`은 삭제될 것을 보여 줍니다.

## ~/.m2에는 무엇이 있나요?

Maven 로컬 레포지토리는 기본으로 `~/.m2/repository`이며, [`localRepository`](https://maven.apache.org/settings.html)가 문서화합니다. Maven은 원격 다운로드를 캐시하고 로컬에서 빌드해 아직 릴리스하지 않은 아티팩트를 담고 있다고 말합니다. 안내는 "디스크 공간이 부족하면 비우는 것"을 제외하고 관리할 필요가 없다고 말합니다. 단서는 두 번째 부분입니다. `mvn install`로 빌드해 발행하지 않은 아티팩트는 거기에만 존재하므로 폴더를 지우기 전에 확인하세요. 옆에는 `~/.m2/settings.xml`과 `settings-security.xml`이 설정과 암호화된 비밀번호를 담고 있으며, 레포지토리의 일부가 아니므로 남겨 둬야 합니다.

더 좁은 정리는 종속성 플러그인의 [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) 목표가 현재 프로젝트의 종속성을 로컬 레포지토리에서 제거합니다.

```
mvn dependency:purge-local-repository -DreResolve=false
```

기본으로 삭제 뒤에 다시 확인하며, `-DreResolve=false`는 그것을 끕니다. 프로젝트 밖에서는 `-DmanualInclude=group:artifact`가 제거할 것을 이름으로 밝힙니다.

## 크기를 먼저 어떻게 확인하나요?

다음은 읽기만 합니다.

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

그런 다음 `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository`는 사라질 수 있는 부분을 보여 줍니다. 측정한 Mac에는 이 폴더 중 어느 것도 존재하지 않아 인용할 크기가 없습니다.

## LightMac이 이 캐시들로 하는 일

앱의 정리는 `~/.gradle/caches`, `native`, `wrapper/dists`, `jdks`, Maven의 `~/.m2/repository`와 `wrapper/dists`, Cargo의 `registry`(cache, src, index)와 `git`을 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. 예외는 직접 만든 로컬 빌드가 들어 있는 `~/.m2/repository`입니다(아래 참조). 7일보다 오래된 Gradle 데몬 로그는 잡동사니로 셉니다. 프로젝트 간 공유되는 `CARGO_TARGET_DIR`은 항상 본인 결정입니다. `~/.cargo/bin`은 절대 건드리지 않습니다. 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. [LightMac이 정리하는 것](/ko/safety/)을 참조하세요.

Maven의 릴리스되지 않은 로컬 빌드는 이 폴더들에서 다운로드로 대체할 수 없는 유일한 것입니다. `~/.m2/repository`에 `mvn install`이나 `publishToMavenLocal`이 넣은 것이 하나라도 있으면 LightMac은 폴더 전체를 검토에 두고 절대 체크하지 않습니다. 다운로드한 것만 있으면 다른 캐시처럼 처리합니다. 관련: [npm, pnpm, Yarn 캐시](/ko/folders/npm-pnpm-yarn-caches/), [Homebrew 캐시](/ko/folders/homebrew-cache/). 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Gradle, [Gradle 사용자 홈 디렉터리](https://docs.gradle.org/current/userguide/directory_layout.html)와 [종속성 캐싱](https://docs.gradle.org/current/userguide/dependency_caching.html). 레이아웃, 보존 기본값, init 스크립트 설정, `--offline`.
- Cargo, [Cargo 홈](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [설정: 캐시](https://doc.rust-lang.org/cargo/reference/config.html), [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). 폴더, 자동 정리 연령과 빈도.
- Maven, [레포지토리 소개](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [설정](https://maven.apache.org/settings.html), [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
