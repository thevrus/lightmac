---
title: Mac이 느린 이유 — 가득 찬 디스크는 그중 하나일 뿐
description: 느린 Mac에는 여러 원인이 있으며 클리너는 그중 하나가 아닙니다. 가득 찬 디스크와 메모리 압박, 로그인 항목, Spotlight, 가상 머신을 구분하는 법을 소개합니다.
date: 2026-12-10
updated: 2026-12-11
---

Apple은 Mac이 느리게 실행되는 이유 다섯 가지를 꼽습니다. 클리너는 그중 없습니다. 시작 디스크 공간 부족, 더 많은 메모리가 필요한 앱, 이 Mac에 맞지 않는 앱, 열어 둔 앱, 또는 디스크 문제입니다. 캐시를 지우면 디스크 공간이 돌아옵니다. 앱은 다음에 열릴 때 캐시를 다시 만듭니다.

## 느려진 증상과 맞는 점검 항목 찾기

반복할 수 있는 한 가지를 하세요. 같은 프로젝트를 열고, 같은 앱을 전환하고, 같은 파일을 불러 오세요. 그런 다음 본 것을 맞춰 보세요.

| 눈에 띄는 것 | 확인할 곳 | Apple이 권장하는 조치 |
| --- | --- | --- |
| 저장 공간이 거의 가득 차서 저장이나 설치가 멈춤 | 시스템 설정, 일반, 저장 공간 | 파일을 다른 디스크로 옮기거나, 더 이상 필요 없는 파일을 삭제하세요 |
| 앱 전환이 버벅거리고 메모리 그래프가 노란색이나 빨간색 | 활동 모니터, 메모리 | 사용하지 않는 앱을 종료하세요. 빨간색은 RAM이 더 필요하다는 뜻입니다 |
| 로그인 후 첫 1분이 느린 부분 | 로그인 항목 및 확장 기능 | 원하지 않는 항목을 끄세요. Shift 키를 한 번 누른 채 로그인하면 항목 없이 로그인됩니다 |
| Spotlight가 인덱싱 중이라고 표시하고 팬이나 디스크가 계속 바쁨 | Spotlight 창 (Command-Space) | 그대로 두세요. 큰 디스크에서는 몇 시간, 며칠이 걸릴 수 있습니다 |
| 하나의 프로그램이 바쁘고 Docker나 다른 가상 머신이 열려 있음 | 활동 모니터, CPU | 작업이 끝나면 해당 프로그램을 종료하세요 |

아래 행은 그 점검 항목들이며, 클리너가 볼 수 없는 부분이 함께 설명되어 있습니다.

## 가득 찬 디스크가 Mac을 느리게 하나요?

예, 시작 디스크가 거의 가득 찼을 때 그렇습니다. [Apple은 시작 디스크를 첫 번째로 꼽습니다.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) 여유 공간이 충분하지 않으면 파일을 다른 곳으로 옮기고 더 이상 필요 없는 것을 삭제하세요. 저장 공간 설정은 파일을 iCloud에 보관하거나 큰 파일을 가리키도록 제안할 수도 있습니다. Apple은 "충분하다"고 볼 기준이 되는 비율을 공개하지 않습니다. 256 GB 디스크와 2 TB 디스크는 같은 가득 찬 비율이라도 같은 문제가 아닙니다.

공간과 속도가 만나는 유일한 지점이 여기입니다. [스와프는 시작 디스크 공간입니다.](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) RAM에서 데이터를 꺼내고 다시 넣는 데 사용됩니다. 메모리도 부족하고 디스크 공간도 부족한 Mac에는 그 데이터를 둘 곳이 없습니다. 이때 공간을 확보하면 실제로 속도가 빨라집니다. 제약이 디스크였기 때문입니다.

그 바이트를 셀 때는 휴지통을 비우세요. 그때까지는 [여전히 사용 중으로 표시됩니다.](https://support.apple.com/en-us/102624) 공간을 확보하면서 지우지 말아야 할 것은 [Mac 클리너가 절대 지우면 안 되는 것](/ko/articles/what-a-mac-cleaner-must-never-delete/)에 있습니다.

## RAM을 확보하면 Mac이 빨라지나요?

아니요. Apple은 여유 메모리가 그 자체만으로는 Mac을 더 빠르게 만들지 않는다고 말합니다. 활동 모니터를 열고 메모리를 클릭한 뒤, 다른 어떤 수치보다 아래 그래프를 읽어 보세요. [Apple의 설명:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- 초록색: Mac이 RAM을 효율적으로 사용하고 있습니다.
- 노란색: 결국 RAM이 더 필요해질 수 있습니다.
- 빨간색: RAM이 더 필요합니다.

같은 안내에서는 여유 메모리나 사용되지 않은 메모리가 그 자체만으로는 컴퓨터를 더 빠르게 만들지 않는다고 말합니다. macOS는 가진 메모리를 사용해 성능을 얻습니다. 캐시된 파일은 그렇지 않아도 사용되지 않는 메모리에 파일을 보관해 두어 앱을 다시 열 때 더 빠르도록 한 것입니다. 다른 무언가가 덮어쓰기 전까지는 남습니다.

"RAM을 확보한다"는 유틸리티는 그 캐시된 파일들을 버리는 것입니다. 수치는 올라갑니다. 다음 실행 때 Apple이 피하려던 비용을 치르게 됩니다. 실제로 큰 앱을 종료하세요. 매일 하는 작업에서도 압박이 빨간색으로 남으면 Mac에는 메모리가 더 필요하거나, 한 번에 하는 작업이 덜 필요합니다. Apple silicon에서는 나중에 RAM을 추가할 수 없는 경우가 일반적입니다. Apple 페이지에서는 Option 키를 누른 채 시스템 정보 앱을 열고 메모리를 클릭한 뒤 업그레이드 가능 메모리를 읽으라고 합니다.

LightMac의 내 Mac 화면은 같은 커널 신호를 세 마디로 사용합니다. 정상: 열어 둔 앱을 위한 공간이 충분합니다. 바쁨: macOS가 메모리를 조여 가며 따라가고 있으며 아직 할 일은 없습니다. 빠듯함: 앱 속도가 느려질 수 있으며 몇 개를 닫으면 도움이 됩니다. 메모리를 대신 비우지는 않습니다.

## 로그인 직후에 Mac이 느린 이유는 무엇인가요?

첫 1분만 느리고 그다음은 괜찮은 Mac은 종종 열어 두라고 한 것들을 아직 여는 중입니다. 로그인 항목은 앱, 문서, 폴더, 서버입니다. 앱 백그라운드 활동은 앱이 열려 있지 않을 때도 작업할 수 있게 허용된 앱 목록입니다. 업데이트 확인, 동기화 같은 작업입니다.

두 목록 모두 시스템 설정, 일반, [로그인 항목 및 확장 기능](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac)에 있습니다. 로그인 항목을 선택하고 제거 버튼을 클릭해 제거하세요. 항목 없이 로그인해 테스트하려면 로그인 버튼을 클릭할 때 [Shift 키를 누른 채로](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) 있거나, 로그인 창을 보지 못한다면 시작 진행 표시줄이 지나가는 동안 Shift 키를 누른 채로 있으세요. 바탕 화면이 나타나면 Shift 키를 놓으세요. 이 건너뛰기는 한 번의 로그인에만 적용됩니다. 목록은 바뀌지 않습니다. Launch agent, daemon, 삭제된 앱의 잔여물은 별도 목록이며, [Apple 이외에 Mac과 함께 시작되는 것](/ko/articles/what-starts-with-your-mac-besides-apple/)에 설명되어 있습니다.

LightMac은 이미 제거한 앱의 잔여물을 포함해 Mac과 함께 시작되는 것을 보여 줄 수 있습니다. 목록은 읽기 전용입니다. 항목을 끄는 일은 여전히 시스템 설정 화면에서 합니다.

## Spotlight 인덱싱이 Mac을 느리게 하나요?

Spotlight는 Mac에 비공개 인덱스를 만듭니다. [Apple 페이지](https://support.apple.com/en-us/102321)는 2026년 8월 25일에 업데이트되었으며, 인덱싱은 Mac을 처음 설정할 때, 소프트웨어 업데이트 뒤, 데이터가 바뀔 때 실행된다고 말합니다. 새 앱, 새 메일, 새 메시지 등입니다. 데이터가 많으면 몇 시간, 며칠이 걸릴 수 있습니다. 이후 업데이트는 더 빠릅니다. Mac을 사용하지 않고, 전원에 연결되어 있고, Wi-Fi나 이더넷에 연결되어 있을 때 더 빨리 끝납니다.

그 일이 진행 중일 때 Command-Space를 누르세요. Spotlight 창 맨 위의 인덱싱 문구는 이 작업이 원인이라는 뜻입니다. 그대로 두세요.

하루 종일 바뀌는 폴더는 인덱스를 계속 업데이트하게 합니다. Apple은 데이터가 바뀔수록 인덱스가 갱신된다고 말합니다. 빌드 출력과 종속성 폴더가 그런 종류의 폴더입니다. 무엇이 돌아오고 무엇이 돌아오지 않는지는 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다. 느려진 현상은 버릴 수 있는 캐시 때문이 아니라, 그것들을 다시 쓰는 작업 때문입니다.

로그인 후 첫 몇 분은 착각하기 쉽습니다. Howard Oakley는 2026년 2월 10일 macOS 26.2를 실행하는 Mac mini M4 Pro에서 로그인 후 약 11분간 Spotlight 프로세스를 기록했고, 바쁜 구간이 대부분 효율성 코어에 있었으며 같은 시간대에 일일 XProtect 검사와 초기 Time Machine 백업이 있었다고 밝혔습니다. [그의 기록은 여기 있습니다.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) 로그인 직후 `mdworker`가 몰리는 현상만으로 인덱스가 깨졌다고 볼 수는 없습니다.

## Docker가 Mac을 느리게 하나요?

그 가상 머신이 실행 중일 때는 그럴 수 있습니다. Mac용 Docker Desktop은 Linux 가상 머신 안에서 컨테이너를 실행합니다. [설정](https://docs.docker.com/desktop/settings-and-maintenance/settings/)은 기본적으로 그 VM에 Mac 메모리 절반을 할당합니다. 그러면 활동 모니터는 게스트 전체를 하나의 프로세스로만 보여 줍니다. 그 안에 있는 데이터베이스가 자체 행으로 표시되지 않습니다.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/)는 기본으로 켜져 있습니다. 컨테이너가 일정 시간(기본 5분, 변경하지 않았다면) 실행되지 않으면 Docker는 VM을 중지합니다. Docker는 이로써 호스트 CPU와 메모리 사용량이 2 GB 이상 줄어든다고 말합니다. Docker 상태 아이콘의 달 모양 아이콘은 VM이 중지되었음을 뜻합니다. 컨테이너를 시작하는 명령은 VM을 깨우며, 첫 명령은 약 3초에서 10초가 걸립니다.

Resource Saver가 꺼져 있거나 컨테이너가 아직 실행 중이면 VM은 켜진 채로 유지되고 Docker를 보고 있지 않아도 Mac은 그 메모리를 씁니다. 작업이 끝나면 Docker Desktop을 종료하세요. 그것이 속도 해결책입니다. Docker의 디스크 이미지를 삭제하는 것은 다른, 파괴적인 행위입니다. [Docker의 Mac FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/)는 디스크 이미지의 최대 크기를 낮추면 이미지가 삭제되고 그와 함께 모든 컨테이너와 이미지가 사라진다고 말합니다. 다른 도구들도 그 파일이 사용하는 공간이 아니라 최대 크기를 보고합니다. 저장 공간 숫자들이 어떻게 벌어지는지는 [파일을 삭제한 뒤에도 Mac 저장 공간이 가득 찬 것처럼 보이는 이유](/ko/articles/why-mac-storage-numbers-disagree/)에 있습니다.

## Mac을 정리하면 빨라지나요?

디스크가 너무 가득 찼을 때만 그렇습니다. 정리는 파일이 실제 캐시였거나, 오래된 로그였거나, 다시 다운로드할 수 있는 설치 프로그램이었을 때 디스크 공간을 되돌려 줍니다. 속도는 위의 경우, 즉 시작 디스크가 작업할 수 없을 만큼 가득 찼을 때만 돌아옵니다. 디스크가 절반 비어 있고 메모리 그래프가 빨간색인 Mac은 클리너가 `~/Library/Caches`를 삭제했다고 해서 빨라지지 않습니다. 캐시를 지운 앱들의 다음 실행이 느려질 뿐입니다.

눈앞의 Mac과 맞는 표의 행을 찾으세요. 그 한 가지만 바꾸세요. 같은 작업을 반복하세요. 아무것도 바뀌지 않았다면 그 행이 잘못된 원인이었습니다.

## 출처

- Apple, [Mac이 느리게 실행될 때](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [활동 모니터에서 메모리 사용량 보기](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). 스왑, 캐시된 파일, 메모리 압박 그래프.
- Apple, [Mac에 RAM이 더 필요한지 확인하기](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). 초록색, 노란색, 빨간색, 그리고 여유 메모리만으로 더 빠른 Mac이 된다는 뜻이 아니라는 설명.
- Apple, [Mac의 저장 공간 확보하기](https://support.apple.com/en-us/102624). 2026년 10월 16일 업데이트.
- Apple, [로그인 항목 및 확장 기능](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [로그인할 때 항목을 자동으로 열기](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Shift 키로 건너뛰는 방법.
- Apple, [Spotlight 인덱싱 정보](https://support.apple.com/en-us/102321). 2026년 8월 25일 업데이트.
- Howard Oakley, [백그라운드에서: Spotlight 인덱싱](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 2026년 2월 10일.
- Docker Docs, [Docker Desktop 설정 변경하기](https://docs.docker.com/desktop/settings-and-maintenance/settings/). 메모리 제한 기본값은 호스트 메모리의 절반.
- Docker Docs, [Resource Saver 모드](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Docker Docs, [Mac용 Docker Desktop FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). 디스크 이미지와 최대 크기를 낮추면 삭제되는 것.
