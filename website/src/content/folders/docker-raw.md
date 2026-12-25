---
title: "Can I delete Docker.raw? Why it looks huge and does not shrink"
description: No. Docker.raw is Docker Desktop's whole disk image, so deleting it loses every image, container and volume. Finder shows its maximum size, not what it uses.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: No. It holds every image, container and volume in Docker Desktop. Prune from inside Docker instead.
comesBack: Images and build cache come back with a pull or a build. Volumes and anything you created inside containers do not.
lightmac: Review only, and not part of Clean. LightMac never deletes Docker.raw or volumes. It can run two narrow prune commands for you.
---

No, do not delete Docker.raw. On a Mac, Docker Desktop keeps its Linux containers and images in one large disk image file, and that file is the whole of Docker's storage. Delete it and every image, container and volume goes with it. If you want the space, prune from inside Docker and read the real size of the file first.

## Where is Docker.raw on a Mac?

Docker's Mac FAQ gives `~/Library/Containers/com.docker.docker/Data/vms/0/data` as the folder, with `Docker.raw` in it. The current location is shown in Settings under VM resources, and you can change it there with Disk image location and Apply. Docker warns against moving the file in Finder, because Docker Desktop can lose track of it.

The path can differ on your Mac if the disk image location was changed, so check Settings before you look in Finder. The Mac we measured on has no Docker installed, so this page has no size measurement of its own.

## Why does Finder show a huge Docker.raw?

Finder, and many other tools, report the maximum size of the file, not the space it uses. The disk image grows as you use it. Docker's own example is a file that uses about 2.3 GB on disk against a 64 GB maximum. A Docker.raw that Finder calls 64 GB may be taking a small fraction of that.

To see the real figure, run this in the data folder:

```
ls -klsh Docker.raw
```

The first number is the blocks actually used. For what sits inside the image, use `docker system df -v`.

## Why does the file not shrink after I prune?

Pruning frees space inside the Linux disk, and Docker then has to hand that space back to the Mac. Docker's FAQ says deleting images frees space, but space is not freed automatically when files are deleted inside running containers, and that the host can take a few minutes to show the change.

To ask Docker to hand space back, the FAQ gives this command:

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Check the result with `ls -klsh Docker.raw` and not with Finder's maximum-size figure.

## What does docker system prune remove?

By default it removes stopped containers, networks not used by a container, dangling images and unused build cache. It asks for confirmation first. Volumes are kept unless you add a flag.

| Command | What it removes |
| --- | --- |
| `docker system df` | Nothing. It shows space used by images, containers, volumes and build cache |
| `docker image prune` | Dangling images only. `-a` adds every image no container uses |
| `docker builder prune` | Build cache. `--filter until=168h` limits it to cache older than a week |
| `docker system prune` | Stopped containers, unused networks, dangling images, build cache |
| `docker system prune --volumes` | The above, plus anonymous volumes no container uses |

Volumes are where databases and other data live, so leave them out unless you know what each one holds. List them first with `docker volume ls`. Docker keeps them out of the default prune so important data is not deleted by accident.

## How do I make Docker.raw smaller for good?

Lowering the disk image size in Settings under VM resources sets a new maximum. Docker's FAQ is clear about the cost: reducing the maximum deletes the current disk image, and all containers and images are lost. Back up anything you need first, and export any volume data you care about.

So the order is: run `docker system df`, prune what is reclaimable, run the reclaim command, then check the real size. Resize only if you accept starting Docker from empty.

## What LightMac does with Docker

Docker is in review, and none of it is in one-click Clean. LightMac's Developer > Docker screen shows what Docker's own prune would free, read from `docker system df`. One button runs exactly `docker builder prune -f --filter until=168h` and `docker image prune -f`, and nothing else. It asks first, because that prune is Docker's own and permanent: no Trash, no Undo. It never deletes Docker.raw or volumes.

The disk images of OrbStack, Colima, Lima, Tart, minikube and Podman are protected and never removed. The app's Clean takes the Buildx local cache at `~/.docker/buildx/cache`, recently used ones included. The `clm` command waits until it has been unused for 3 days. Docker Model Runner models in `~/.docker/models` wait in review, since `docker model pull` fetches them again. Files LightMac removes itself go to the Trash, and Undo puts them back. The full list is on [What LightMac cleans](/en/safety/).

Docker's data is only one of the big stores. [Ollama models](/en/folders/ollama-models/) and [Hugging Face downloads](/en/folders/huggingface-cache/) also come back only by downloading again, and [Homebrew's cache](/en/folders/homebrew-cache/) is the cheap one. The wait for each is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Docker, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Disk image path, maximum versus actual size, reclaim command, resizing.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). What it removes, and `--volumes`.
- Docker, [Prune unused Docker objects](https://docs.docker.com/engine/manage-resources/pruning/). Image, container, volume and build cache pruning, and `until` filters.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` for detail.
- Docker, [Docker Desktop settings](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Disk image location and disk usage limit.
