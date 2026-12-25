---
title: "Kann ich Docker.raw löschen? Warum es riesig aussieht und nicht schrumpft"
description: Nein. Docker.raw ist Dockers gesamtes Disk-Image von Docker Desktop, also verliert das Löschen jedes Image, jeden Container und jedes Volume. Finder zeigt seine maximale Größe, nicht den Verbrauch.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: Nein. Es hält jedes Image, jeden Container und jedes Volume in Docker Desktop. Bereinigen Sie stattdessen in Docker.
comesBack: Images und Build-Cache kommen mit einem Pull oder Build zurück. Volumes und alles, was Sie in Containern erstellt haben, tun das nicht.
lightmac: Nur Prüfung und nicht Teil von „Bereinigen“. LightMac löscht Docker.raw oder Volumes niemals. Es kann zwei enge Prune-Befehle für Sie ausführen.
---

Nein, löschen Sie Docker.raw nicht. Auf einem Mac hält Docker Desktop seine Linux-Container und -Images in einer großen Disk-Image-Datei, und diese Datei ist Dockers gesamter Speicher. Löschen Sie sie, geht jedes Image, jeder Container und jedes Volume mit. Wollen Sie den Platz, bereinigen Sie in Docker und lesen Sie zuerst die echte Größe der Datei.

## Wo ist Docker.raw auf einem Mac?

Dockers Mac-FAQ gibt `~/Library/Containers/com.docker.docker/Data/vms/0/data` als Ordner an, mit `Docker.raw` darin. Der aktuelle Ort wird unter Einstellungen bei VM-Ressourcen gezeigt, und Sie können ihn dort mit „Disk-Image-Standort“ und „Anwenden“ ändern. Docker warnt davor, die Datei im Finder zu verschieben, weil Docker Desktop sie aus den Augen verlieren kann.

Der Pfad kann auf Ihrem Mac abweichen, wenn der Disk-Image-Standort geändert wurde, also prüfen Sie die Einstellungen, bevor Sie im Finder schauen. Auf dem Mac, den wir gemessen haben, ist kein Docker installiert, also hat diese Seite keine eigene Größenmessung.

## Warum zeigt Finder ein riesiges Docker.raw?

Finder und viele andere Tools melden die maximale Größe der Datei, nicht den genutzten Platz. Das Disk-Image wächst mit Ihrer Nutzung. Dockers eigenes Beispiel ist eine Datei, die etwa 2,3 GB auf der Festplatte nutzt gegenüber einer maximalen Größe von 64 GB. Ein Docker.raw, das Finder 64 GB nennt, kann einen kleinen Bruchteil davon belegen.

Um die echte Zahl zu sehen, führen Sie dies im Datenordner aus:

```
ls -klsh Docker.raw
```

Die erste Zahl sind die tatsächlich genutzten Blöcke. Für das, was im Image sitzt, nutzen Sie `docker system df -v`.

## Warum schrumpft die Datei nach dem Bereinigen nicht?

Das Bereinigen gibt Platz in der Linux-Festplatte frei, und Docker muss diesen Platz dann an den Mac zurückgeben. Dockers FAQ sagt, Images zu löschen gibt Platz frei, aber Platz wird nicht automatisch freigegeben, wenn Dateien in laufenden Containern gelöscht werden, und der Host kann einige Minuten brauchen, um die Änderung zu zeigen.

Um Docker zu bitten, Platz zurückzugeben, gibt die FAQ diesen Befehl:

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Prüfen Sie das Ergebnis mit `ls -klsh Docker.raw` und nicht mit Finders Zahl zur maximalen Größe.

## Was entfernt docker system prune?

Standardmäßig entfernt es gestoppte Container, Netzwerke, die kein Container nutzt, baumelnde Images und ungenutzten Build-Cache. Es fragt zuerst um Bestätigung. Volumes bleiben, es sei denn, Sie fügen ein Flag hinzu.

| Befehl | Was er entfernt |
| --- | --- |
| `docker system df` | Nichts. Er zeigt von Images, Containern, Volumes und Build-Cache genutzten Platz |
| `docker image prune` | Nur baumelnde Images. `-a` fügt jedes Image hinzu, das kein Container nutzt |
| `docker builder prune` | Build-Cache. `--filter until=168h` begrenzt ihn auf Cache, der älter als eine Woche ist |
| `docker system prune` | Gestoppte Container, ungenutzte Netzwerke, baumelnde Images, Build-Cache |
| `docker system prune --volumes` | Das Obige plus anonyme Volumes, die kein Container nutzt |

Volumes sind der Ort, an dem Datenbanken und andere Daten leben, also lassen Sie sie heraus, es sei denn, Sie wissen, was jedes einzelne enthält. Listen Sie sie zuerst mit `docker volume ls` auf. Docker hält sie aus dem Standard-Prune heraus, damit wichtige Daten nicht versehentlich gelöscht werden.

## Wie mache ich Docker.raw dauerhaft kleiner?

Die Senkung der Disk-Image-Größe in den Einstellungen bei VM-Ressourcen setzt eine neue Obergrenze. Dockers FAQ ist klar zu den Kosten: Die Senkung der Obergrenze löscht das aktuelle Disk-Image, und alle Container und Images gehen verloren. Sichern Sie zuerst alles, was Sie brauchen, und exportieren Sie alle Volume-Daten, die Ihnen wichtig sind.

Die Reihenfolge ist also: Führen Sie `docker system df` aus, bereinigen Sie, was zurückgewinnbar ist, führen Sie den Reclaim-Befehl aus, dann prüfen Sie die echte Größe. Verkleinern Sie nur, wenn Sie akzeptieren, Docker von leer zu starten.

## Was LightMac mit Docker tut

Docker steht zur Prüfung, und nichts davon ist in der Bereinigung mit einem Klick. LightMacs Bildschirm „Entwickler > Docker“ zeigt, was Dockers eigenes Bereinigen freigeben würde, gelesen aus `docker system df`. Eine Schaltfläche führt exakt `docker builder prune -f --filter until=168h` und `docker image prune -f` aus, und sonst nichts. Sie fragt zuerst, weil dieses Bereinigen Dockers eigenes und dauerhaftes ist: kein Papierkorb, kein Rückgängig. Sie löscht Docker.raw oder Volumes niemals.

Die Disk-Images von OrbStack, Colima, Lima, Tart, minikube und Podman sind geschützt und werden niemals entfernt. „Bereinigen“ in der App nimmt den lokalen Buildx-Cache unter `~/.docker/buildx/cache`, auch wenn er kürzlich verwendet wurde. Der Befehl `clm` wartet, bis er 3 Tage ungenutzt war. Docker-Model-Runner-Modelle in `~/.docker/models` warten in der Prüfung, da `docker model pull` sie erneut abruft. Dateien, die LightMac selbst entfernt, gehen in den Papierkorb, und Rückgängig legt sie zurück. Die vollständige Liste steht in [Was LightMac bereinigt](/de/safety/).

Dockers Daten sind nur einer der großen Speicher. [Ollama-Modelle](/de/folders/ollama-models/) und [Hugging-Face-Downloads](/de/folders/huggingface-cache/) kommen ebenfalls nur durch erneutes Herunterladen zurück, und [Homebrews Cache](/de/folders/homebrew-cache/) ist der günstige. Die Wartezeit für jeden steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Docker, [FAQs zu Docker Desktop für Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Disk-Image-Pfad, maximale gegenüber tatsächlicher Größe, Reclaim-Befehl, Verkleinern.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). Was er entfernt und `--volumes`.
- Docker, [Ungenutzte Docker-Objekte bereinigen](https://docs.docker.com/engine/manage-resources/pruning/). Image-, Container-, Volume- und Build-Cache-Bereinigung und `until`-Filter.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` für Details.
- Docker, [Docker-Desktop-Einstellungen](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Disk-Image-Standort und Grenze für Festplattennutzung.
