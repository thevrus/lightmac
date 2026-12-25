---
title: Warum Mac-Speicherzahlen nach dem Löschen von Dateien nicht übereinstimmen
description: Der Papierkorb, bereinigbarer Platz und ein dünnes Disk-Image ändern jeweils, was „frei“ bedeutet. Hier sehen Sie, welche Mac-Speicherzahl Sie heute tatsächlich freigeben können.
date: 2026-12-10
updated: 2026-12-11
---

Speicher kann drei verschiedene Dinge „belegt“ nennen. Nur eines ist Platz, den Sie heute freigeben können. Der Papierkorb hält seine Dateien noch. Bereinigbarer Platz wird als verfügbar und als belegt gezählt. Ein dünnes Disk-Image kann so groß aussehen wie seine Grenze, während es viel weniger nutzt. Lesen Sie sie getrennt.

## Warum hat das Löschen von Dateien keinen Platz freigegeben?

Eine Datei in den Papierkorb zu verschieben gibt die Festplatte nicht frei. [Apple sagt, der Platz kommt zurück, wenn Sie den Papierkorb leeren.](https://support.apple.com/en-us/102624) Bis dahin hat die Speicheranzeige recht, diese Dateien weiter zu zählen, und eine Bereinigung, die beim Papierkorb stoppte, hat die Arbeit, die die Zahl auf dem Bildschirm andeutet, nicht beendet.

Schauen Sie in den Papierkorb, bevor Sie ihn leeren. Der Sinn dieser Wartezeit ist, dass Sie eine Datei zurücklegen können. LightMac legt Entferntes dorthin, sodass „freigegeben“ in der App Platz ist, der zurückkommt, wenn der Papierkorb geleert wird, nicht wenn die Bereinigung endet. Nach 7 Tagen löscht LightMac, was „Bereinigen“ verschoben hat, außer Sie schalten das in den Einstellungen aus.

## Warum sagt ein Installer, die Festplatte sei voll, wenn Finder Platz zeigt?

[Apple trennt zwei Wörter, die Menschen als eins behandeln.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) Freier Platz ist physisch offen. Verfügbarer Platz ist freier Platz plus bereinigbare Caches. Dieselben Bytes können zugleich verfügbar und belegt sein.

Darum kann Finder geräumig aussehen, während ein Installer sagt, die Festplatte sei voll. Der Installer fragte nach physisch freiem Platz. Die Speicheranzeige antwortete mit verfügbarem Platz, bereinigbarer eingeschlossen. Keine Zahl ist ein Fehler. Sie sind Antworten auf verschiedene Fragen.

Sie leeren „Bereinigbares“ nicht als Ordner. macOS lässt es fallen, wenn ein Download, eine Kopie oder eine Installation den Platz braucht. Ihm mit einem Bereiniger nachzujagen, als wäre es ein Haufen Müll mit einem Pfad, ist die Art, wie Menschen am Ende etwas löschen, das nie ein Cache war. Was Sie nicht berühren dürfen, während Sie echten Platz schaffen, steht in [Was ein Mac-Bereiniger niemals löschen darf](/de/articles/what-a-mac-cleaner-must-never-delete/).

## Wie lösche ich lokale Time-Machine-Snapshots?

Time Machine hält lokale Snapshots auf dem Mac, damit Sie eine Datei wiederherstellen können, wenn die Sicherungsfestplatte abgesteckt ist. [Apples Seite](https://support.apple.com/en-us/102154), aktualisiert am 6. Juli 2026, sagt, die Startfestplatte bekommt etwa einmal pro Stunde einen Snapshot, 24 Stunden behalten, plus einen Snapshot der letzten erfolgreichen Sicherung, bis Platz gebraucht wird, plus einen, der vor einem macOS-Update genommen wird.

Dieselbe Seite sagt, Ihr Mac zählt Snapshot-Platz als verfügbaren Speicher. Snapshots sollen einen Download, eine Kopie oder eine Installation nicht blockieren. Time Machine löscht sie, wenn sie altern, und wenn etwas anderes den Platz braucht. Auf einer Festplatte mit reichlich freiem Platz dürfen sie bleiben.

Wollen Sie sie jetzt fort haben, nutzen Apples eigene Schritte kein Terminal. Öffnen Sie die Time-Machine-Einstellungen (Systemeinstellungen, Allgemein, Time Machine auf macOS Ventura und neuer). Klicken Sie auf „Optionen“, wählen Sie bei Backup-Häufigkeit „Manuell“ und klicken Sie auf „Fertig“. Warten Sie einige Minuten. Schalten Sie den Zeitplan wieder ein. Time Machine erinnert sich weiterhin an die Sicherungsfestplatten.

Sie können zuerst schauen. Wählen Sie im Festplattendienstprogramm „Ansicht“ und dann „APFS-Snapshots anzeigen“ und wählen Sie das Startvolume. Die Tabelle hat eine Spalte „Art“. Ein Time-Machine-Snapshot und ein System-Snapshot sind nicht dieselbe Zeile. Dieser Artikel gibt keinen Befehl, der jeden Snapshot auf der Festplatte löscht. Sie aufzulisten genügt, um zu sehen, ob welche existieren:

```
tmutil listlocalsnapshots /
```

Dieser Befehl liest nur.

## Warum ist Docker.raw so groß?

Docker Desktop hält Linux-Container und -Images in einem Disk-Image auf dem Mac. [Dockers Mac-FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) sagt, andere Tools können die maximale Größe dieser Datei zeigen, nicht den genutzten Platz. Einstellungen, Ressourcen, Erweitert zeigt beide Zahlen: die Obergrenze und was das Image tatsächlich verbraucht.

Finder ist oft das Tool, das die Obergrenze zeigt. Eine Datei, die dort enorm aussieht, kann einen Bruchteil davon nutzen. Sie im Finder zu löschen, wirft die Linux-Maschine weg: Images, Container und Volumes. Die Senkung der maximalen Größe tut dasselbe. Docker sagt, das aktuelle Image werde gelöscht, und alles darin geht mit ihm.

Um zu sehen, was tatsächlich zurückgewinnbar ist, fragen Sie Docker, aus einem normalen Terminal-Fenster:

```
docker system df
```

`docker system prune` entfernt gestoppte Container, ungenutzte Netzwerke, baumelnde Images und Build-Cache. Es fragt zuerst. Es entfernt Volumes nicht, es sei denn, Sie fügen ein Flag hinzu, das dieser Artikel nicht hinzufügen wird, weil Volumes Datenbanken und andere Daten halten, die Sie behalten wollten. Docker zu beenden, wenn Sie damit fertig sind, ist die Geschwindigkeitsfrage, behandelt in [Warum ist mein Mac langsam?](/de/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## An welcher Zahl sollten Sie handeln

| Was Sie ansehen | Was sie einschließt | Was Sie heute tun können |
| --- | --- | --- |
| Speicher, nach einer Bereinigung, die den Papierkorb nutzte | Dateien, die noch im Papierkorb sitzen | Öffnen Sie den Papierkorb, prüfen Sie ihn, leeren Sie ihn |
| Verfügbarer Platz, größer als freier Platz | Freier Platz plus bereinigbare Caches und lokale Snapshots | Lassen Sie macOS diesen Platz abgeben, wenn etwas ihn braucht |
| Eine riesige Datei im Finder, ein Docker-Disk-Image | Die maximale Größe des Images, die weit über den genutzten Bytes liegen kann | Lesen Sie die tatsächliche Größe in Dockers Einstellungen. Bereinigen Sie in Docker |

Ist die Startfestplatte wirklich voll und der Mac langsam deswegen, ist das ein anderes Problem als eine Zahl, die nur voll aussieht. Die Checks für einen langsamen Mac stehen im oben verlinkten Artikel.

## Quellen

- Apple, [Speicherplatz auf dem Mac freigeben](https://support.apple.com/en-us/102624). Aktualisiert am 16. Oktober 2026. Der Papierkorb hält die Bytes, bis Sie ihn leeren.
- Apple, [Dateien auf Ihrem Mac finden und löschen](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Freier Platz und verfügbarer Platz.
- Apple, [Über lokale Time-Machine-Snapshots](https://support.apple.com/en-us/102154). Aktualisiert am 6. Juli 2026. Wie lange Snapshots bleiben und auf welche Weise Apple sagt, sie zu löschen.
- Apple, [APFS-Snapshots im Festplattendienstprogramm ansehen](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Docker Docs, [FAQs zu Docker Desktop für Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Maximale Größe gegenüber verbrauchtem Platz und was die Senkung der Grenze löscht.
