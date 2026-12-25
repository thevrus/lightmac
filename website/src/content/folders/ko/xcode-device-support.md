---
title: "Xcode iOS DeviceSupport를 지워도 되나요? 무엇이 들어 있고 무엇이 돌아오나요"
description: 예. DeviceSupport 폴더는 연결한 기기의 심볼 복사본입니다. 해당 OS 버전을 가진 기기가 다음에 연결되면 Xcode가 천천히 다시 복사합니다.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: 예. 연결한 기기용 심볼 파일을 담고 있으며, 프로젝트나 아카이브는 아닙니다.
comesBack: 예, 해당 OS 버전을 가진 기기가 다음에 연결될 때 기기에서 다시 복사됩니다. 그 이후 첫 연결은 느립니다.
lightmac: 원클릭 정리는 플랫폼마다 최신 OS 버전을 유지하고 60일간 사용하지 않은 오래된 버전을 가져갑니다.
---

예, `~/Library/Developer/Xcode/iOS DeviceSupport`를 지울 수 있습니다. Xcode에 연결한 기기들의 운영 체제용 디버그 심볼 캐시입니다. 본인 것은 그 안에 없습니다. 해당 OS 버전을 가진 기기를 다시 연결하면 심볼이 다시 복사되며 그 첫 연결은 느립니다.

Apple은 이 폴더를 문서화하지 않으므로 이 페이지는 폴더 용도와 LightMac이 관찰한 것만 말합니다. 내부를 약속하지 않습니다.

## iOS DeviceSupport에는 무엇이 있나요?

연결한 기기의 OS 버전마다 폴더가 하나씩 있으며, 다른 플랫폼용 형제 폴더가 더 있습니다. 각 폴더는 해당 OS용 심볼을 담고 있으며 Xcode는 기기에서 앱을 디버깅할 때 사용합니다. 앱 호출은 프로젝트에 없는 시스템 코드를 부르며, 그 심볼들이 그것을 설명합니다.

|| 폴더 | 플랫폼 |
|| --- | --- |
|| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone 및 iPad |
|| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
|| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
|| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
|| `~/Library/Developer/Xcode/macOS DeviceSupport` | 디버깅하는 다른 Mac |

모든 Mac에서 네 개 모두를 볼 수는 없습니다. 폴더는 기기에서 연결한 플랫폼에 대해서만 존재합니다. 저희 Mac 중 한 대에서는 어느 것도 존재하지 않았는데, 물리 기기를 연결한 적이 없었기 때문입니다.

## DeviceSupport를 지워도 안전한가요?

예. 이 파일들은 복사본이며 기기가 원본입니다. OS 버전이 오래되고 그것을 실행하는 기기가 없다면 폴더가 다시 필요 없을 수 있습니다. 필요하다면 Xcode가 다시 가져옵니다. 평소 비용은 Xcode가 기기를 디버깅용으로 준비하는 동안의 기다림입니다.

폴더를 손으로 비우기 전에 Xcode를 종료하세요. Xcode가 제거 중인 폴더에 쓰는 것을 피합니다.

## 얼마나 많은 공간을 되돌릴 수 있나요?

연결한 OS 버전마다 폴더를 담고 있으므로 여러 릴리스를 거쳐 업데이트한 휴대전화는 여러 개를 남길 수 있습니다. 결정하기 전에 본인 폴더가 얼마나 큰지 확인하세요.

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

그 명령은 읽기만 합니다. 더 이상 기기를 가지지 않은 버전의 폴더가 제거할 가치가 있는 것입니다. 최신 버전이 다음 연결 때 필요할 가능성이 가장 큽니다.

## LightMac이 DeviceSupport로 하는 일

LightMac은 각 플랫폼 폴더에서 최신 OS 버전을 유지하고 그대로 둡니다. 오래된 버전은 60일간 사용하지 않은 뒤 원클릭 Clean에 갑니다. 심볼 캐시는 3일 뒤에 갑니다. 제거한 모든 것은 휴지통으로 가고 실행 취소로 되돌립니다.

그 규칙은 아마도 사용할 폴더를 유지하고 지나간 것들을 비웁니다. Clean이 가져갈 수 있는 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

## DeviceSupport는 시뮬레이터나 아카이브와 같나요?

아니요. DeviceSupport는 물리 기기용입니다. [시뮬레이터](/ko/folders/xcode-simulators/)는 별도 폴더이며 시뮬레이터 기기는 돌아오지 않는 앱과 데이터를 담고 있습니다. [아카이브](/ko/folders/xcode-archives/)는 배포한 빌드이며 Apple은 보관하라고 말합니다. 세 가지 중 DeviceSupport가 스스로 돌아오는 것입니다.

각 개발자 폴더가 돌아오는 데 걸리는 시간은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Apple, [디버깅 정보를 포함해 앱 빌드하기](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). 디버그 심볼이란 무엇이며 디버깅에 왜 필요한지.
- Apple, [Device Hub에서 시뮬레이션 및 물리 기기 관리하기](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Xcode와 물리 기기 페어링하기.
- Apple은 DeviceSupport 폴더 자체에 대한 페이지를 발행하지 않습니다. 폴더 이름과 플랫폼별 형제는 저희 Mac과 LightMac 규칙을 확인해 얻었습니다.
