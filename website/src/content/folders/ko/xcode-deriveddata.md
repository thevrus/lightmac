---
title: "Xcode DerivedData를 지워도 되나요? 무엇이 들어 있고 비용은 얼마인가요"
description: 예. ~/Library/Developer/Xcode/DerivedData는 빌드 출력입니다. 삭제하면 프로젝트마다 전체 빌드 한 번과 새 인덱스가 필요하며 본인 것은 그 안에 없습니다.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: 예. 빌드 출력, 인덱스, 로그를 담고 있습니다. 소스, git 기록, 아카이브는 그 안에 없습니다.
comesBack: 오래된 빌드와 테스트 로그를 제외하고 모두 돌아옵니다. 각 프로젝트의 다음 빌드는 전체 빌드이며 인덱싱이 처음부터 시작됩니다.
lightmac: 앱의 정리는 DerivedData를 가져가며, Xcode가 닫혀 있으면 최근 폴더도 포함합니다. 삭제된 프로젝트의 폴더는 바로 가져갑니다.
measured: 기본 폴더에서 1.6 MB, 그리고 하나의 Swift 패키지 안에 같은 종류의 출력이 1.4 GB (2026년 12월)
---

예, Xcode DerivedData를 지울 수 있습니다. `~/Library/Developer/Xcode/DerivedData`는 Xcode가 빌드한 것을 넣는 곳입니다. 컴파일된 제품, 코드 인덱스, 빌드 로그, Swift 패키지 체크아웃입니다. 어느 것도 소스가 아닙니다. 지우면 각 프로젝트의 다음 빌드는 처음부터 시작합니다. 비용은 전부입니다.

## DerivedData 안에는 무엇이 있나요?

프로젝트마다 폴더가 하나씩 있으며, 프로젝트 이름에 해시를 더한 이름으로, 예를 들어 `MyApp-abcdefghijklmnop`입니다. 각 폴더 안에는 다음이 있습니다.

|| 폴더 | 담고 있는 것 |
|| --- | --- |
|| `Build` | 컴파일된 앱, 프레임워크, 중간 오브젝트 파일 |
|| `Index.noindex` | 코드 완성, 정의로 이동, 검색 뒤의 인덱스 |
|| `Logs` | Xcode Report 탐색기의 빌드, 테스트, 실행 로그 |
|| `SourcePackages` | 체크아웃한 Swift 패키지와 다운로드한 바이너리 아티팩트 |

프로젝트 폴더 옆에는 `ModuleCache.noindex`, `CompilationCache.noindex` 같은 공유 캐시가 앉아 있습니다. 모든 프로젝트가 이것들을 사용하며 다음 빌드가 다시 채웁니다.

## DerivedData를 지워도 안전한가요?

예. 오래된 빌드와 테스트 로그를 제외하고 잃는 것은 없습니다. 빌드가 모두 다시 씁니다. Finder에서 비운다면 먼저 Xcode를 종료하세요. 그렇지 않으면 Xcode가 방금 제거한 폴더에 쓰는 중일 수 있습니다.

Xcode 27은 Derived Data 삭제 메뉴 항목을 추가했으며, 열린 프로젝트에 대해 폴더를 비웁니다. [WWDC26 Xcode lab](https://developer.apple.com/videos/play/wwdc2026/8013/)에서 Xcode 팀은 사용할 만한 이유 두 가지를 제시했습니다. 디스크가 다 닳았거나, 빌드가 멈춘 경우입니다. 또한 실패를 고치려고 비우는 것은 보통 버그를 우회하는 것이며, 계속 돌아오는 실패는 버그 보고서가 마땅하다고도 말했습니다.

## DerivedData를 어떻게 삭제하나요?

가장 좁은 것부터 가장 넓은 것까지 세 가지 방법입니다.

1. Xcode 27에서는 열린 프로젝트에 대해 Derived Data 삭제를 사용하세요.
2. 폴더를 보려면 Xcode > 설정 > 위치로 가서 Derived Data 경로 옆 화살표를 클릭하세요.
3. 모두 비우려면 Xcode를 종료하고 이것을 실행하세요.

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

그 명령은 휴지통을 건너뜁니다. Finder에서 폴더를 휴지통으로 끌어도 같은 일을 하며 실행 취소할 수 있습니다.

## DerivedData 폴더가 거의 비어 있는 이유는 무엇인가요?

저희 Mac 중 한 대에서 기본 폴더는 공유 캐시 두 개뿐인 1.6 MB를 담고 있었습니다. 빌드 출력은 다른 곳에 있었습니다. 터미널에서 빌드한 Swift 패키지는 자체 `.build/out` 폴더에 1.4 GB를 넣었으며, `Intermediates.noindex`, `Products`, `ModuleCache.noindex`로 DerivedData처럼 배치되어 있었습니다. `swift build --help`가 이유를 밝힙니다. 기본 빌드 엔진이 이제 Swift Build이며 Xcode가 사용하는 엔진과 같고, 패키지의 `.build` 폴더에 쓴다는 것입니다. `xcodebuild -derivedDataPath <folder>`를 넘기는 빌드 스크립트도 고의로 같은 일을 합니다.

`~/Library/Developer/Xcode/DerivedData`를 비워도 그 폴더들 중 어느 것도 닿지 않습니다. 빌드 캐시가 작다고 판단하기 전에 프로젝트에서 `.build` 폴더와 DerivedData라는 이름의 폴더를 찾으세요.

## DerivedData를 삭제하면 Xcode가 빨라지나요?

그 자체만으로는 아닙니다. 이후 첫 빌드는 캐시된 것이 없어 느립니다. 그 뒤 빌드는 평소 속도로 실행됩니다. 비우는 것으로 고칠 수 있는 것은 깨진 상태입니다. 오래된 인덱스 결과, 깨끗하게 시작해야만 성공하는 빌드, 업데이트를 거부하는 미리 보기 같은 것입니다. 그것이 본인 문제가 아니라면 얻는 것은 디스크 공간뿐입니다.

## LightMac이 DerivedData로 하는 일

LightMac은 각 DerivedData 폴더가 어떤 프로젝트에 속하는지 읽습니다. 프로젝트가 디스크에서 사라지면 아무것도 그 폴더를 다시 빌드하지 않으므로 원클릭 정리에 바로 갑니다. 프로젝트가 여전히 있으면, Xcode가 열려 있는 동안 앱의 정리는 최근에 사용한 폴더를 그대로 둡니다. Xcode가 닫혀 있으면 최근 프로젝트의 폴더를 가져갈 수 있으며, 다음 빌드는 전체 빌드가 됩니다. `clm` 명령은 폴더를 3일간 사용하지 않을 때까지 기다립니다. LightMac이 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다. 정리할 수 있는 것의 전체 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

다른 큰 Xcode 폴더들은 다르게 작동합니다. [시뮬레이터](/ko/folders/xcode-simulators/)는 넣은 앱과 데이터를 담고 있습니다. [기기 지원](/ko/folders/xcode-device-support/)은 해당 기기를 다시 연결할 때만 돌아오며, [아카이브](/ko/folders/xcode-archives/)는 절대 돌아오지 않습니다. 각 개발자 폴더를 지운 뒤 기다리는 시간은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Apple, [Xcode 팁과 요령 그룹 랩](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26 세션 8013. Derived Data 삭제 메뉴와 Xcode 팀이 사용할 만하다고 생각하는 때.
- Apple, `xcodebuild(1)` man 페이지(터미널에서 `man xcodebuild`). `-derivedDataPath`는 파생 데이터용 폴더를 설정합니다.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), Xcode 뒤의 빌드 엔진이며 기본으로 `swift build` 뒤의 엔진입니다. Swift 6.4에서 `swift build --help`로 확인했습니다.
