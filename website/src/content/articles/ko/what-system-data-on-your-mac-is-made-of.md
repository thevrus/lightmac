---
title: Mac의 시스템 데이터가 무엇인지, 어떻게 줄이는지
description: 시스템 데이터는 Mac의 남은 항목 행이며 비울 수 있는 폴더가 아닙니다. 그 안에 실제로 무엇이 있는지, 어떤 부분에 손댈 수 있는지 지도로 보여 줍니다.
date: 2026-12-10
updated: 2026-12-11
---

시스템 데이터는 남은 항목 행이며, 폴더 하나씩 줄여 나갑니다. [Apple은 그 범주를 범주로서 관리할 수 없다고 말합니다.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) 로그, 캐시, 가상 메모리 파일, 폰트, 플러그인, 앱 지원이 들어 있습니다. 크기는 Mac 상태에 따라 바뀝니다. 그 안에 있는 실제 폴더를 다룹니다. 행 전체를 한 번에 체크하는 클리너는 어떤 파일을 가리키는지 모릅니다.

## Mac에서 시스템 데이터란 무엇인가요?

[Apple 저장 공간 글](https://support.apple.com/en-us/102624)은 때로 기타로 표시되는 시스템 데이터를, 애플리케이션, 문서, 사진이나 다른 이름 있는 행에 들지 않는 Apple 및 타사 파일이 사용하는 공간으로 부릅니다. 범주는 측정입니다. Finder에 그 이름으로 있는 폴더가 아닙니다.

LightMac 내 Mac 화면의 Mac의 시스템 데이터란 무엇인가요?는 아래 폴더들을 이 Mac에서 측정합니다. 아무것도 제거하지 않습니다. 원클릭 정리는 여전히 경로가 있는 junk, cold, idle 항목만 가져갑니다.

|| 그 행에 들어간 것 | 누가 손대야 하나 | 자세한 위치 |
|| --- | --- | --- |
|| 캐시와 로그 | 앱이 다시 만드는 것을 알게 된 뒤 본인 | 아래, 그리고 빌드 폴더의 개발자 페이지 |
|| 휴지통, 정리 가능 공간, 로컬 스냅샷 | 대부분 macOS. 휴지통은 본인이 비웁니다 | [파일을 삭제한 뒤에도 Mac 저장 공간이 가득 찬 것처럼 보이는 이유](/ko/articles/why-mac-storage-numbers-disagree/) |
|| iPhone 및 iPad 백업 | 폴더 이름이 아닌 Finder 백업 목록에서 본인 | 아래 |
|| Docker, Xcode, 시뮬레이터, 패키지 폴더 | 무엇이 돌아오는지 알고 본인 | [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/) |
|| 이미 제거한 앱의 지원 파일 | 번들 ID로 맞춘 본인 | [Mac 앱을 삭제한 뒤 무엇이 남나요](/ko/articles/what-remains-after-you-delete-a-mac-app/) |
|| `/System`, 스왑, 다른 사용자의 홈 | 그대로 두세요 | 아래 |

## 캐시와 로그를 지워도 안전한가요?

`~/Library/Caches`와 `~/Library/Logs`에 대해서는 예입니다. Application Support에 대해서는 아니오입니다. `~/Library/Caches`와 `~/Library/Logs`는 이 행의 평범한 내용입니다. 앱은 캐시를 잃어도 살아남도록 되어 있습니다. 다음 실행이 다시 만드는 동안 느려집니다. 그 교환은 디스크 공간을 대가로 한 기다림이며 Mac을 더 빠르게 만들지는 않습니다. 느린 Mac과 가득 찬 디스크가 다른 문제인 때는 [Mac이 느린 이유](/ko/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/)에 있습니다.

Application Support는 같은 애매한 행에 분류되어 있으며 캐시가 아닙니다. 거기에 있는 데이터베이스가 메일, 채팅, 라이브러리의 유일한 복사본일 수 있습니다. 그것들은 남습니다. 목록은 [Mac 클리너가 절대 지우면 안 되는 것](/ko/articles/what-a-mac-cleaner-must-never-delete/)에 있습니다.

## 스냅샷, 휴지통, 동시에 비어 있고 찬 공간

세 가지는 끌고 나갈 수 있는 잡동사니 더미가 아니면서 이 행을 부풀립니다.

휴지통의 파일은 비울 때까지 사용 중인 것으로 셉니다. 로컬 Time Machine 스냅샷은 사용 가능 저장 공간으로 셉니다. Apple은 오래되거나 무언가가 공간이 필요할 때 삭제합니다. 정리 가능 공간은 사용 중과 사용 가능 양쪽으로 나타날 수 있습니다. 같은 바이트, 두 가지 답입니다.

그 어느 것도 시스템 데이터라는 이름의 폴더를 삭제한다고 고쳐지지 않습니다. 그런 폴더는 없기 때문입니다. 별도 숫자와 Apple이 로컬 스냅샷을 버리는 자체 방식은 [파일을 삭제한 뒤에도 Mac 저장 공간이 가득 찬 것처럼 보이는 이유](/ko/articles/why-mac-storage-numbers-disagree/)에 있습니다.

## Mac에서 오래된 iPhone 백업을 어떻게 삭제하나요?

Finder는 백업을 `~/Library/Application Support/MobileSync/Backup/`에 저장합니다. [Apple 페이지](https://support.apple.com/en-us/108809)는 2026년 10월 20일에 업데이트되었으며 이동 > 폴더로 이동에서 그 폴더를 열라고 말합니다. 백업은 휴대전화 이름이 아니라 긴 식별자로 이름 지은 디렉터리입니다. 그래서 Finder에서 하나를 골라 버리지 않습니다.

기기를 연결하고 Finder 사이드바에서 선택한 뒤 일반을 열고 백업 관리를 클릭하세요. 목록에는 기기와 날짜가 표시됩니다. 삭제하거나, 그 백업이 교체되지 않기를 원하면 보관하세요. Apple은 삭제한 백업을 복구할 수 없다고 말합니다. 삭제해도 휴대전화 자체의 것은 제거되지 않습니다.

더 이상 없는 휴대전화의 백업이면서 그 데이터가 지금 쓰는 휴대전화에 있는 것이, 이 행을 아무 쓸모 없이 사용하는 것입니다. 여전히 사용하는 휴대전화의 최신 백업이 보관할 것이며, 단 iCloud에 이미 최신 복사본이 있을 때는 예외입니다.

## Docker, Xcode, 제거한 앱들

DerivedData, 기기 심볼, 시뮬레이터 런타임, `node_modules`, Docker 디스크 이미지는 개발자 Mac에서 시스템 데이터를 지배할 만큼 큽니다. 파일 종류가 한 가지가 아닙니다. 일부는 다음 컴파일 때 다시 빌드됩니다. 아카이브, Docker 볼륨, lockfile이 없는 프로젝트는 그렇지 않습니다. 그 구분은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)입니다.

지원 파일, 로그인 헬퍼, Homebrew 기록은 앱 자체가 휴지통에 들어간 뒤에도 여기에 앉아 있을 수 있습니다. 번들 ID로 맞추고, 다른 설치된 앱이 여전히 사용하는 폴더는 그대로 두세요. 그 검사는 [Mac 앱을 삭제한 뒤 무엇이 남나요](/ko/articles/what-remains-after-you-delete-a-mac-app/)입니다.

## 그대로 두는 것

`/System`은 macOS입니다. 스왑과 슬립 이미지는 Apple이 이 범주에 포함하는 가상 메모리 파일입니다. Mac이 실행 중이기 때문에 존재합니다. 제거하는 것은 정리가 아니며, 그것들을 제공하는 클리너는 잘못된 것을 겨냥하고 있습니다.

다른 사용자의 홈 폴더는 그들 파일입니다. 고의로 설치한 폰트는 본인 것입니다. 여전히 사용하는 앱이 실행 시 로드하는 플러그인은 그 앱의 것이며, 저장 공간 바가 시스템 데이터에 분류했어도 마찬가지입니다.

## macOS 업데이트 뒤 시스템 데이터가 왜 커졌나요?

사람들은 업데이트 직후 시스템 데이터가 튀었다고 보고합니다. Apple 커뮤니티 스레드인 [Tahoe 26.2 업그레이드 뒤 700 GB](https://discussions.apple.com/thread/256239409)와 [150 GB](https://discussions.apple.com/thread/256265577) 같은 글입니다. 그 시점에 Apple이 문서화한 두 가지 일이 일어납니다. Time Machine이 [macOS 업데이트 전에 로컬 스냅샷을 찍고](https://support.apple.com/en-us/102154) 디스크에 앉아 있다가 Time Machine이 제거합니다. Spotlight가 [소프트웨어 업데이트 뒤 다시 인덱싱하며](https://support.apple.com/en-us/102321), 데이터가 많으면 몇 시간이나 며칠이 걸릴 수 있습니다. Apple은 어느 하나가 그 크기만큼의 점프를 설명한다고 말하지 않습니다.

Mac에 전원을 연결한 채 하루를 보내고 바를 다시 읽어 보세요. 여전히 크다면 `tmutil listlocalsnapshots /`가 스냅샷이 있는지 보여 줍니다. 읽기만 합니다. Apple이 그것들을 버리는 단계는 [파일을 삭제한 뒤에도 Mac 저장 공간이 가득 찬 것처럼 보이는 이유](/ko/articles/why-mac-storage-numbers-disagree/)에 있습니다.

## 아무것도 지우지 않았는데 숫자가 바뀌는 이유

Apple은 범주가 Mac의 현재 상태에 따라 달라진다고 말합니다. 재시작하면 임시 파일이 떨어져 나갑니다. [안전 모드로 시작하기](https://support.apple.com/en-us/102624)는 일부 시스템 캐시를 비우며, 그것들은 작업하면서 다시 만들어집니다. 스냅샷은 저절로 오래되어 사라집니다. 클리너 없이 바가 줄어들 수 있고, 앱이 캐시를 다시 만들거나 Time Machine이 다른 스냅샷을 찍어 같은 날 다시 커질 수 있습니다.

숫자가 크다면 표와 맞는 행을 여세요. 그 한 가지만 바꾸세요. 다시 셀 시간이 지난 뒤 바를 다시 읽으세요. 재계산은 즉시가 아니며, "시스템 데이터"를 단일 버튼으로 두 번째로 시도해도 그렇게 만들 수 없습니다.

## 출처

- Apple, [Mac의 저장 공간 설정 변경하기](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). 시스템 데이터는 범주로서 관리할 수 없습니다. 로그, 캐시, 가상 메모리 파일, 폰트, 앱 지원, 플러그인을 포함하며 Mac 상태에 따라 바뀝니다.
- Apple, [Mac의 저장 공간 확보하기](https://support.apple.com/en-us/102624). 2026년 10월 16일 업데이트. 시스템 데이터(또는 기타)는 더 구체적인 범주에 속하지 않는 모든 것입니다. 안전 모드는 일부 시스템 캐시를 비웁니다.
- Apple, [Time Machine 로컬 스냅샷 정보](https://support.apple.com/en-us/102154). 2026년 7월 6일 업데이트. macOS 업데이트 전에 스냅샷을 찍습니다.
- Apple, [Spotlight 인덱싱 정보](https://support.apple.com/en-us/102321). 2026년 8월 25일 업데이트. 소프트웨어 업데이트 뒤 인덱싱이 다시 실행됩니다.
- Apple Community, [Tahoe 26.2 업그레이드 뒤 시스템 데이터 700 GB](https://discussions.apple.com/thread/256239409)와 [시스템 데이터 150 GB를 차지하는 문제 고치기](https://discussions.apple.com/thread/256265577). 개별 보고이며 설문조사가 아닙니다.
- Apple, [iPhone, iPad, iPod touch 백업 위치 및 관리하기](https://support.apple.com/en-us/108809). 2026년 10월 20일 업데이트. MobileSync 경로와 Finder에서 백업 삭제하기. 삭제한 백업은 복구할 수 없습니다.
