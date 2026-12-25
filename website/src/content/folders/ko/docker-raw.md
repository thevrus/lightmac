---
title: "Docker.raw를 지워도 되나요? 거대해 보이고 줄어들지 않는 이유"
description: 아니요. Docker.raw는 Docker Desktop의 디스크 이미지 전체이므로 삭제하면 모든 이미지, 컨테이너, 볼륨을 잃습니다. Finder는 사용하는 양이 아니라 최대 크기를 보여 줍니다.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: 아니요. Docker Desktop 안의 모든 이미지, 컨테이너, 볼륨을 담고 있습니다. 대신 Docker 안에서 정리하세요.
comesBack: 이미지와 빌드 캐시는 pull이나 build로 돌아옵니다. 볼륨과 컨테이너 안에서 만든 것은 돌아오지 않습니다.
lightmac: 검토만 해당하며 Clean의 일부가 아닙니다. LightMac은 Docker.raw나 볼륨을 절대 삭제하지 않습니다. 좁은 prune 명령 두 개를 대신 실행할 수 있습니다.
---

아니요, Docker.raw를 지우지 마세요. Mac에서 Docker Desktop은 Linux 컨테이너와 이미지를 하나의 큰 디스크 이미지 파일에 보관하며, 그 파일이 Docker 저장소 전체입니다. 삭제하면 모든 이미지, 컨테이너, 볼륨이 함께 사라집니다. 공간을 원한다면 Docker 안에서 정리하고 먼저 파일의 실제 크기를 읽으세요.

## Mac에서 Docker.raw는 어디에 있나요?

Docker의 Mac FAQ는 `~/Library/Containers/com.docker.docker/Data/vms/0/data`를 폴더로, 그 안에 `Docker.raw`가 있다고 제시합니다. 현재 위치는 VM 리소스 아래 설정에서 표시되며, 디스크 이미지 위치와 적용으로 거기서 바꿀 수 있습니다. Docker는 Docker Desktop이 파일을 잃을 수 있으므로 Finder에서 파일을 옮기지 말라고 경고합니다.

디스크 이미지 위치를 바꿨다면 Mac에서의 경로는 다를 수 있으므로 Finder에서 찾기 전에 설정을 확인하세요. 측정한 Mac에는 Docker가 설치되어 있지 않아 이 페이지에는 자체 크기 측정이 없습니다.

## Finder가 Docker.raw를 거대하게 보여 주는 이유는 무엇인가요?

Finder와 다른 많은 도구는 파일이 사용하는 공간이 아니라 최대 크기를 보고합니다. 디스크 이미지는 사용할수록 커집니다. Docker 자체 예시는 디스크에서 약 2.3 GB를 사용하면서 최대가 64 GB인 파일입니다. Finder가 64 GB라고 부르는 Docker.raw가 그중 작은 일부만 차지하고 있을 수 있습니다.

실제 수치를 보려면 데이터 폴더에서 이것을 실행하세요.

```
ls -klsh Docker.raw
```

첫 번째 숫자는 실제로 사용된 블록입니다. 이미지 안에 무엇이 있는지는 `docker system df -v`를 사용하세요.

## 정리한 뒤에 파일이 줄어들지 않는 이유는 무엇인가요?

정리는 Linux 디스크 안의 공간을 확보하며, Docker는 그 공간을 Mac에 되돌려 줘야 합니다. Docker FAQ는 이미지 삭제로 공간이 확보되지만, 실행 중인 컨테이너 안에서 파일을 삭제할 때는 공간이 자동으로 확보되지 않으며 호스트가 변화를 표시하는 데 몇 분이 걸릴 수 있다고 말합니다.

Docker에 공간 반환을 요청하려면 FAQ는 이 명령을 제시합니다.

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

결과는 Finder의 최대 크기 수치가 아니라 `ls -klsh Docker.raw`로 확인하세요.

## docker system prune은 무엇을 제거하나요?

기본으로 중지된 컨테이너, 컨테이너가 사용하지 않는 네트워크, 매달린 이미지, 사용하지 않는 빌드 캐시를 제거합니다. 먼저 확인을 요청합니다. 플래그를 추가하지 않으면 볼륨은 유지됩니다.

|| 명령 | 제거하는 것 |
|| --- | --- |
|| `docker system df` | 아무것도 아닙니다. 이미지, 컨테이너, 볼륨, 빌드 캐시가 사용하는 공간을 보여 줍니다 |
|| `docker image prune` | 매달린 이미지만 제거합니다. `-a`는 컨테이너가 사용하지 않는 모든 이미지를 더합니다 |
|| `docker builder prune` | 빌드 캐시를 제거합니다. `--filter until=168h`는 일주일보다 오래된 캐시로 제한합니다 |
|| `docker system prune` | 중지된 컨테이너, 사용하지 않는 네트워크, 매달린 이미지, 빌드 캐시 |
|| `docker system prune --volumes` | 위 항목에 더해 컨테이너가 사용하지 않는 익명 볼륨 |

볼륨에는 데이터베이스와 다른 데이터가 살므로, 각 볼륨이 무엇을 담고 있는지 알지 못하면 빼 두세요. 먼저 `docker volume ls`로 나열하세요. Docker는 중요한 데이터가 실수로 삭제되지 않도록 기본 정리에서 볼륨을 제외합니다.

## Docker.raw를 영구적으로 작게 만드는 법은 무엇인가요?

VM 리소스 아래 설정에서 디스크 이미지 크기를 낮추면 새 최대값이 설정됩니다. Docker FAQ는 그 비용을 분명히 밝힙니다. 최대값을 줄이면 현재 디스크 이미지가 삭제되고 모든 컨테이너와 이미지를 잃습니다. 필요한 것은 먼저 백업하고, 신경 쓰는 볼륨 데이터는 내보내세요.

순서는 이렇습니다. `docker system df`를 실행하고, 회수 가능한 것을 정리하고, reclaim 명령을 실행한 뒤 실제 크기를 확인하세요. 빈 상태에서 Docker를 시작하는 것을 받아들일 때만 크기를 조정하세요.

## LightMac이 Docker로 하는 일

Docker는 검토에 있으며 원클릭 Clean의 일부는 아닙니다. LightMac의 개발자 > Docker 화면은 `docker system df`에서 읽은 Docker 자체 prune이 확보할 것을 보여 줍니다. 버튼 하나가 정확히 `docker builder prune -f --filter until=168h`와 `docker image prune -f`만 실행하며 다른 것은 없습니다. 먼저 묻습니다. 그 prune은 Docker 자체의 것이며 영구적이기 때문입니다. 휴지통도, 실행 취소도 없습니다. Docker.raw나 볼륨은 절대 삭제하지 않습니다.

OrbStack, Colima, Lima, Tart, minikube, Podman의 디스크 이미지는 보호되며 절대 제거되지 않습니다. 앱의 정리는 `~/.docker/buildx/cache`의 Buildx 로컬 캐시를 최근에 사용한 것까지 가져갑니다. `clm` 명령은 3일간 사용하지 않을 때까지 기다립니다. `~/.docker/models`의 Docker Model Runner 모델은 `docker model pull`이 다시 가져오므로 검토에서 기다립니다. LightMac이 직접 제거하는 파일은 휴지통으로 가고 실행 취소로 되돌립니다. 전체 목록은 [LightMac이 정리하는 것](/ko/safety/)에 있습니다.

Docker 데이터는 큰 저장소 중 하나일 뿐입니다. [Ollama 모델](/ko/folders/ollama-models/)과 [Hugging Face 다운로드](/ko/folders/huggingface-cache/)도 다시 다운로드해야만 돌아오며, [Homebrew 캐시](/ko/folders/homebrew-cache/)가 싼 것입니다. 각각의 기다림은 [Mac의 개발자 파일: 지울 수 있는 것과 돌아오는 것](/ko/articles/what-developer-files-on-a-mac-come-back/)에 있습니다.

## 출처

- Docker, [Mac용 Docker Desktop FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). 디스크 이미지 경로, 최대 크기 대 실제 크기, reclaim 명령, 크기 조정.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). 제거하는 것과 `--volumes`.
- Docker, [사용하지 않는 Docker 객체 정리](https://docs.docker.com/engine/manage-resources/pruning/). 이미지, 컨테이너, 볼륨, 빌드 캐시 정리, `until` 필터.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). 자세히 보려면 `-v`.
- Docker, [Docker Desktop 설정](https://docs.docker.com/desktop/settings-and-maintenance/settings/). 디스크 이미지 위치와 디스크 사용량 한계.
