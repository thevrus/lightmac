---
title: "Xcode 시뮬레이터를 지워도 되나요? 기기와 런타임, 안전하게 구분하기"
description: 예, 하지만 하나의 이름 아래 두 가지 다른 것이 숨겨져 있습니다. 기기는 테스트 앱과 데이터를 담고 있습니다. 런타임은 큰 OS 이미지이며 Xcode가 다시 다운로드할 수 있습니다.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: 대부분 그렇습니다. 런타임은 다시 가져올 수 있는 다운로드입니다. 기기는 넣은 앱과 데이터를 담고 있으며 그것들은 돌아오지 않습니다.
comesBack: 런타임은 Xcode에서 다시 다운로드됩니다. 삭제한 기기는 빈 상태로 다시 만들 수 있습니다. 앱과 데이터는 사라졌습니다.
lightmac: 원클릭 정리는 런타임이 제거되어 더 이상 시작할 수 없는 시뮬레이터만 가져갑니다. 다른 모든 시뮬레이터는 본인을 기다립니다.
measured: 저희 Mac 중 한 대에서 런타임 두 개(iOS 26.5, iOS 27.0)에 걸쳐 시뮬레이터 여섯 대(CoreSimulator/Devices)에서 23 GB, 가장 큰 시뮬레이터가 6.07 GB, 가장 작은 것이 2.35 GB, Xcode 27.3에서 (2026년 12월)
---

예, 시뮬레이터를 지울 수 있지만 "시뮬레이터"는 두 가지를 뜻하며 다르게 동작합니다. 런타임은 운영 체제 이미지이며 Xcode는 요청할 때마다 다시 다운로드합니다. 기기는 자체 앱과 데이터를 가진 시뮬레이션 휴대전화 하나입니다. 기기를 삭제하는 것은 캐시를 비우는 것보다 휴대전화를 초기화하는 것에 가깝습니다.

## 시뮬레이터 기기와 런타임은 어떻게 다른가요?

런타임은 iOS(또는 watchOS, tvOS, visionOS) 시스템 자체입니다. 기기는 런타임 하나에서 실행되도록 설정한 iPhone 같은 모델입니다.

|| | 기기 | 런타임 |
|| --- | --- | --- |
|| 무엇인가 | 앱, 설정, 파일을 가진 시뮬레이션 휴대전화 하나 | 기기가 부팅하는 OS 이미지 |
|| 어디 | `~/Library/Developer/CoreSimulator/Devices`, 기기마다 폴더 하나 | Xcode가 관리하며 그 폴더 안에 있지 않습니다 |
|| 삭제하면 잃는 것 | 테스트 앱과 그 데이터 | 런타임 안의 것은 없습니다. 그 위에 만든 기기는 다시 설치하기 전까지 부팅이 멈추고 LightMac Clean이 그때 가져갑니다 |
|| 제거 방법 | Device Hub, 또는 `simctl delete` | Xcode > 설정 > 구성 요소, 또는 `simctl runtime delete` |

저희 Mac 중 한 대에서 Devices 폴더는 런타임 두 개에 걸쳐 시뮬레이터 여섯 대에서 23 GB였습니다. 가장 큰 시뮬레이터는 6.07 GB, 가장 작은 것은 2.35 GB였습니다. `xcrun simctl runtime list`는 런타임 두 개를 별도 디스크 이미지로 보여 줬으므로 그 23 GB에는 포함되지 않았습니다.

## 사용하지 않는 런타임을 어떻게 삭제하나요?

Xcode에서 Xcode > 설정을 선택하고 구성 요소를 클릭하세요. [Apple 문서](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)는 Xcode가 설치된 각 구성 요소와 회수할 수 있는 저장 공간을 보여 준다고 말합니다. 기타 설치된 플랫폼 아래 런타임 옆 정보 버튼을 클릭하고 삭제를 클릭하세요. 되돌리려면 가져오기 버튼을, 오래된 릴리스에는 플랫폼 추가를 사용하세요.

터미널에서는 먼저 나열하세요. 나열은 읽기만 합니다.

```
xcrun simctl runtime list
```

`xcrun simctl runtime help`는 삭제 옵션을 보여 줍니다. 특정 런타임, `--notUsedSinceDays <days>`, `--unusable`, `--outdated`입니다. 삭제될 것을 출력하고 아무것도 삭제하지 않는 `--dry-run`도 있습니다. 먼저 그것을 실행하세요.

## simctl delete unavailable은 무엇을 하나요?

현재 Xcode가 실행할 수 없는 시뮬레이터 기기를 삭제합니다. `xcrun simctl help delete`는 그것을 "현재 Xcode SDK가 지원하지 않는 기기"를 삭제하는 것으로 설명합니다. 런타임을 제거한 뒤에는 그 위에 만든 기기가 부팅 방법이 없이 남으며 이 명령이 그것들을 비웁니다.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

첫 명령은 사용할 수 없음으로 표시된 기기를 보여 줍니다. 같은 도움말 텍스트에는 다른 두 형태가 나열되어 있습니다. `unused-default`는 사용한 적 없는 기본 기기를 제거하고, `all`은 모든 기기를 제거합니다. 이렇게 삭제한 기기는 사라집니다. 앱과 데이터는 돌아오지 않습니다.

## 시뮬레이터 기기를 지워도 안전한가요?

Mac과 소스 코드에 대해서는 안전합니다. 기기 안의 어떤 것도 소스가 아닙니다. 잃는 것은 거기에 설정한 것입니다. 로그인한 테스트 계정, 손으로 채운 데이터베이스, 시드한 앱 상태 같은 것입니다. 스크립트로 다시 만들 수 있다면 삭제 비용은 없습니다. 만들 수 없다면 기기를 보관하세요.

새 기기를 항상 만들 수 있습니다. Apple이 [시뮬레이션 및 물리 기기 관리](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) 아래 문서화한 Device Hub는 설치된 모든 런타임에 시뮬레이터를 만들며, `xcrun simctl create <name> <device type> [<runtime>]`도 같은 일을 합니다. 새 기기는 비어 시작합니다.

CoreSimulator 폴더를 손으로 휴지통으로 끌지 마세요. Xcode와 `simctl`은 기기 목록을 유지하며, 뒤로 몰래 제거한 폴더는 아무것도 가리키지 않는 항목을 남깁니다.

## LightMac이 시뮬레이터로 하는 일

LightMac은 시뮬레이터 기기를 cold로 취급하며, 원클릭 Clean은 런타임이 제거되어 더 이상 시작할 수 없을 때만 가져갑니다. 다른 모든 기기는 원하는 앱과 데이터를 담고 있을 수 있으므로 선택을 기다립니다. LightMac이 제거한 기기는 휴지통으로 가고 실행 취소로 되돌립니다.

더 작은 시뮬레이터 파일은 평범한 캐시입니다. 각 기기의 `data/tmp` 폴더와 `~/Library/Logs/CoreSimulator`는 잡동사니입니다. `CoreSimulator/Caches`, `~/Library/Developer/XCPGDevices`의 Playground 시뮬레이터, `~/Library/Developer/Xcode/UserData/Previews`의 SwiftUI 미리 보기 시뮬레이터는 캐시이며 앱의 정리는 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. 해당 런타임의 시뮬레이터는 다음에 부팅될 때 캐시를 다시 만듭니다. 전체 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

이웃한 Xcode 폴더들은 다른 규칙을 따릅니다. [DerivedData](/ko/folders/xcode-deriveddata/)는 다음 빌드 때 돌아오는 빌드 출력이며, [기기 지원](/ko/folders/xcode-device-support/)은 해당 OS 버전을 가진 기기가 연결될 때 돌아옵니다. 각 기다림이 얼마나 긴지는 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)을 보세요.

## 출처

- Apple, [추가 Xcode 구성 요소 다운로드 및 설치하기](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). 구성 요소 설정, 회수 가능 저장 공간 수치, 런타임 삭제.
- Apple, [Device Hub에서 시뮬레이션 및 물리 기기 관리하기](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). 시뮬레이터 추가 및 제거.
- `xcrun simctl help delete`, `xcrun simctl runtime help`, `xcrun simctl help create`, macOS에서 Xcode 27.3으로 실행. 위에 인용한 삭제 및 런타임 옵션.
