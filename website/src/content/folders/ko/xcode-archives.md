---
title: "Xcode 아카이브를 지워도 되나요? Apple이 배포한 빌드를 보관하라는 이유"
description: 빌드가 App Store나 TestFlight에 없을 때만 가능합니다. Apple은 배포하는 모든 빌드의 아카이브를 보관하라고 말합니다. 충돌 보고서에 그 dSYM이 필요하기 때문입니다.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: 절대 배포하지 않은 빌드에만 해당합니다. Apple은 배포하는 모든 빌드의 아카이브를 유지하라고 말합니다.
comesBack: 아니오. 아카이브는 한 번 만든 빌드입니다. 나중에 같은 소스를 다시 빌드해도 같은 dSYM은 나오지 않습니다.
lightmac: 한 번도 클릭하지 않고 검토만 해당합니다. LightMac은 아카이브와 프로젝트 안의 .xcarchive 파일도 본인이 결정하도록 나열합니다.
---

그 빌드를 절대 배포하지 않았다면 가능합니다. `~/Library/Developer/Xcode/Archives`에는 Product > Archive로 만든 아카이브가 들어 있으며, Xcode 문서에서 Apple 지침은 분명합니다. "배포하는 앱의 각 빌드에 대해 Xcode 아카이브를 유지해야 합니다." 대부분의 개발자 폴더와 달리 아카이브를 다시 만드는 것은 없습니다.

## Xcode 아카이브에는 무엇이 있나요?

아카이브는 디버깅 정보와 함께 앱을 빌드한 것으로, `.xcarchive` 번들로 저장됩니다. Apple의 [앱 아카이브 만들기](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app)는 배포할 때 Xcode가 고른 방법에 맞게 아카이브 내용을 다시 포장한다고 말합니다. 아카이브할 때 [Xcode는 앱의 모든 바이너리와 `dSYM` 파일을 모아](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) 그 안에 저장합니다.

Archives 오거나이저(Window > Organizer, 앱 선택, Products 아래 Archives)에서 볼 수 있습니다. 파일은 위 경로 아래에 앉아 있으므로 Finder에서도 볼 수 있습니다.

## Apple이 아카이브를 보관하라고 하는 이유는 무엇인가요?

충돌 보고서 때문입니다. 바이너리와 그 `dSYM` 파일은 빌드 UUID로 묶여 있으며, UUID가 동일할 때만 호환됩니다. 다른 Xcode 버전이나 빌드 설정으로 같은 소스를 다시 빌드하면 UUID가 맞지 않습니다. Apple 페이지는 "배포하는 특정 빌드의 `dSYM` 파일"을 보관하라고 말합니다.

일치하는 dSYM이 없으면 충돌 보고서는 16진 주소 목록입니다. 올바른 dSYM 파일이 Mac에 있으면 Xcode가 충돌 보고서에 심볼 이름을 더합니다. Apple은 아카이브가 없으면 "충돌 보고서로 문제를 진단할 수 없을 수 있다"고도 말합니다.

## 어떤 아카이브를 지워도 안전한가요?

|| 아카이브 | 지워도 안전한가요? |
|| --- | --- |
|| 업로드하거나 내보내지 않은 빌드 | 보통 예 |
|| TestFlight나 App Store에 있는 빌드 | dSYM을 다른 곳에 저장하지 않았다면 보관하세요 |
|| 배포한 각 버전의 최신 빌드 | 보관하세요 |
|| 더 이상 누구도 실행할 수 없는 버전의 빌드 | 본인 결정 |

빌드와 함께 심볼을 업로드했다면 App Store Connect가 Crashes 오거나이저로 전달하는 충돌 보고서에 심볼 이름을 더할 수 있습니다. Archives 오거나이저에서 아카이브를 선택하고 디버그 심볼을 그 안으로 다운로드할 수도 있으며, [Apple의 Xcode 도움말](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html)에 따르면 여전히 가진 아카이브에 심볼이 없을 때 도움이 됩니다.

아카이브를 버리기 전에 dSYM을 바이너리와 대조해 확인하세요.

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

UUID가 일치하면 쌍이 함께 속한다는 뜻입니다.

## 아카이브를 삭제하면 공간이 많이 확보되나요?

앱에 따라 다릅니다. 각 아카이브는 전체 빌드와 그 심볼을 담고 있으므로 폴더는 배포하는 모든 버전과 함께 커집니다. 결정하기 전에 확인하세요. 명령은 읽기만 합니다.

```
du -sh ~/Library/Developer/Xcode/Archives
```

측정한 Mac에는 Archives 폴더가 없어 이 페이지는 크기를 제시하지 않습니다.

## LightMac이 아카이브로 하는 일

LightMac은 한 번의 클릭으로 아카이브를 절대 가져가지 않습니다. 아카이브는 검토 등급에 있습니다. 볼 수 있도록 나열되며, 선택할 때만 제거됩니다. `~/Library/Developer/Xcode/Archives`와 프로젝트 안의 모든 `.xcarchive`가 해당합니다. 제거한 것은 휴지통으로 가고 실행 취소로 되돌리지만, 휴지통에서 비운 아카이브는 돌아오지 않습니다. Clean이 가져갈 수 있는 것은 [LightMac이 정리하는 것](/ko/safety/)에 나열되어 있습니다.

다른 Xcode 폴더는 비우기 더 안전합니다. [DerivedData](/ko/folders/xcode-deriveddata/)는 다음 컴파일 때 다시 빌드되고, [기기 지원](/ko/folders/xcode-device-support/)은 기기가 연결될 때 다시 복사됩니다. 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Apple, [디버깅 정보를 포함해 앱 빌드하기](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). 빌드 UUID, dSYM 파일 보관, 배포한 각 아카이브를 유지하라는 지침.
- Apple, [앱 아카이브 만들기](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). 아카이브란 무엇인지와 Archives 오거나이저.
- Apple, [충돌 보고서와 기기 로그로 문제 진단하기](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). 배포 전에 아카이브를 유지하세요.
- Apple, [디버그 심볼 다운로드](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode가 선택한 아카이브에 dSYM 파일을 삽입합니다.
