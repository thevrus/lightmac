---
title: Was Systemdaten auf Ihrem Mac sind und wie Sie sie verkleinern
description: Systemdaten sind die Restzeile auf einem Mac, kein Ordner, den Sie leeren können. Hier ist die Karte dessen, was tatsächlich darin ist, und welcher Teil berührt werden darf.
date: 2026-12-10
updated: 2026-12-11
---

Systemdaten sind die Restzeile, und Sie verkleinern sie Ordner für Ordner. [Apple sagt, Sie können diese Kategorie nicht als Kategorie verwalten.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Sie hält Protokolle, Caches, Virtual-Memory-Dateien, Schriften, Plug-ins und App-Support. Die Größe ändert sich mit dem Zustand des Macs. Sie befassen sich mit den echten Ordnern darin. Ein Bereiniger, der die ganze Zeile auf einmal anhakt, weiß nicht, welche Datei er meint.

## Was sind Systemdaten auf einem Mac?

[Apples Speicherartikel](https://support.apple.com/en-us/102624) nennt Systemdaten, manchmal als „Andere“ bezeichnet, den Platz, den Apple- und Drittanbieter-Dateien nutzen, die nicht in Programme, Dokumente, Fotos oder die anderen benannten Zeilen passen. Die Kategorie ist eine Messung. Sie ist kein Ordner im Finder mit diesem Namen.

LightMacs Bildschirm „Mein Mac“, „Was sind Systemdaten?“, misst die Ordner unten auf diesem Mac. Er entfernt nichts. Die Bereinigung mit einem Klick nimmt weiterhin nur Elemente der Stufen Müll, kalt und ruhend, jedes mit einem Pfad.

| Was in der Zeile landete | Wer sie berühren sollte | Wo das Detail steht |
| --- | --- | --- |
| Caches und Protokolle | Sie, nachdem Sie wissen, dass die App sie neu aufbaut | Unten und die Entwicklerseite für Build-Ordner |
| Der Papierkorb, bereinigbarer Platz, lokale Snapshots | Größtenteils macOS. Sie leeren den Papierkorb selbst | [Warum Mac-Speicherzahlen nach dem Löschen von Dateien nicht übereinstimmen](/de/articles/why-mac-storage-numbers-disagree/) |
| iPhone- und iPad-Sicherungen | Sie, aus Finders Sicherungsliste, nicht nach Ordnername | Unten |
| Docker, Xcode, Simulatoren, Paketordner | Sie, wissend, was zurückkommt | [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/) |
| Support-Dateien von Apps, die Sie bereits entfernt haben | Sie, abgeglichen über die Bundle-ID | [Was nach dem Löschen einer Mac-App zurückbleibt](/de/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, Swap, Home-Ordner anderer Benutzer | Lassen Sie sie | Unten |

## Ist es sicher, Caches und Protokolle zu löschen?

Ja für `~/Library/Caches` und `~/Library/Logs`. Nein für Application Support. `~/Library/Caches` und `~/Library/Logs` sind die gewöhnlichen Inhalte dieser Zeile. Eine App soll den Verlust eines Caches überleben. Der nächste Start ist langsamer, während sie ihn neu aufbaut. Dieser Tausch ist Festplattenplatz gegen eine Wartezeit und macht den Mac nicht schneller. Wann ein langsamer Mac und eine volle Festplatte verschiedene Probleme sind, steht in [Warum ist mein Mac langsam?](/de/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support wird in derselben vagen Zeile abgelegt und ist kein Cache. Eine Datenbank darin kann die einzige Kopie Ihrer Mails, Ihrer Chats oder einer Mediathek sein. Diese bleiben. Die Liste steht in [Was ein Mac-Bereiniger niemals löschen darf](/de/articles/what-a-mac-cleaner-must-never-delete/).

## Snapshots, der Papierkorb und Platz, der zugleich frei und belegt ist

Drei Dinge blähen diese Zeile auf, ohne ein Haufen Müll zu sein, den man herausziehen kann.

Dateien im Papierkorb zählen weiter, bis Sie ihn leeren. Lokale Time-Machine-Snapshots werden als verfügbarer Speicher gezählt, und Apple löscht sie, wenn sie altern, oder wenn etwas den Platz braucht. Bereinigbarer Platz kann zugleich als belegt und als verfügbar erscheinen. Dieselben Bytes, zwei Antworten.

Nichts davon wird behoben, indem man einen Ordner namens Systemdaten löscht, denn einen solchen gibt es nicht. Die separaten Zahlen und Apples eigener Weg, lokale Snapshots fallen zu lassen, stehen in [Warum Mac-Speicherzahlen nach dem Löschen von Dateien nicht übereinstimmen](/de/articles/why-mac-storage-numbers-disagree/).

## Wie lösche ich alte iPhone-Sicherungen auf einem Mac?

Finder speichert Sicherungen unter `~/Library/Application Support/MobileSync/Backup/`. [Apples Seite](https://support.apple.com/en-us/108809), aktualisiert am 20. Oktober 2026, rät, diesen Ordner über „Gehe zu > Gehe zu Ordner“ zu öffnen. Jede Sicherung ist ein Verzeichnis mit einer langen Kennung benannt, nicht mit dem Namen des Telefons. Darum wählen Sie keine im Finder aus und werfen sie weg.

Schließen Sie das Gerät an, wählen Sie es in der Finder-Seitenleiste, öffnen Sie „Allgemein“ und klicken Sie auf „Sicherungen verwalten“. Die Liste zeigt Gerät und Datum. Löschen Sie oder archivieren Sie, wenn Sie nicht möchten, dass diese Sicherung ersetzt wird. Apple sagt, eine gelöschte Sicherung könne nicht wiederhergestellt werden. Sie zu löschen entfernt nichts vom Telefon selbst.

Eine Sicherung eines Telefons, das Sie nicht mehr haben und dessen Daten auf dem Telefon leben, das Sie jetzt nutzen, ist die, die diese Zeile nutzlos belegt. Die neueste Sicherung eines Telefons, das Sie noch nutzen, ist die, die Sie behalten, es sei denn, iCloud hat bereits eine aktuelle Kopie.

## Docker, Xcode und die entfernten Apps

DerivedData, Geräte-Symbole, Simulator-Runtimes, `node_modules` und Dockers Disk-Image sind groß genug, um auf einem Entwickler-Mac Systemdaten zu dominieren. Sie sind nicht eine Art Datei. Manche werden bei der nächsten Kompilierung neu aufgebaut. Archive, Docker-Volumes und ein Projekt ohne Lockfile tun das nicht. Diese Teilung ist [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

Support-Dateien, Anmelde-Helfer und eine Homebrew-Aufzeichnung können hier sitzen, nachdem die App selbst im Papierkorb ist. Stimmen Sie sie über die Bundle-ID ab und lassen Sie einen Ordner, den eine andere installierte App noch nutzt. Dieser Check ist [Was nach dem Löschen einer Mac-App zurückbleibt](/de/articles/what-remains-after-you-delete-a-mac-app/).

## Was Sie in Ruhe lassen

`/System` ist macOS. Swap und das Sleep-Image sind die Virtual-Memory-Dateien, die Apple in diese Kategorie einschließt. Sie existieren, weil der Mac läuft. Sie zu entfernen ist keine Bereinigung, und ein Bereiniger, der sie anbietet, zielt auf das Falsche.

Die Home-Ordner anderer Benutzer sind deren Dateien. Schriften, die Sie absichtlich installiert haben, sind Ihre. Ein Plug-in, das eine App, die Sie noch nutzen, beim Start lädt, gehört zu dieser App, selbst wenn die Speicherleiste es unter Systemdaten ablegte.

## Warum wuchsen Systemdaten nach einem macOS-Update?

Menschen berichten, Systemdaten springen direkt nach einem Update, in Apple-Community-Threads wie [700 GB nach dem Tahoe-26.2-Upgrade](https://discussions.apple.com/thread/256239409) und [150 GB](https://discussions.apple.com/thread/256265577). Zwei Dinge, die Apple dokumentiert, geschehen in jenem Moment. Time Machine [nimmt vor einem macOS-Update einen lokalen Snapshot](https://support.apple.com/en-us/102154) und er sitzt auf der Festplatte, bis Time Machine ihn entfernt. Spotlight [indiziert nach einem Softwareupdate erneut](https://support.apple.com/en-us/102321), was bei vielen Daten Stunden oder Tage dauern kann. Apple sagt nicht, eines davon erkläre einen Sprung dieser Größe.

Geben Sie dem Mac einen Tag am Netz und lesen Sie die Leiste erneut. Ist sie immer noch groß, zeigt `tmutil listlocalsnapshots /`, ob Snapshots vorhanden sind. Es liest nur. Apples Schritte, sie fallen zu lassen, stehen in [Warum Mac-Speicherzahlen nach dem Löschen von Dateien nicht übereinstimmen](/de/articles/why-mac-storage-numbers-disagree/).

## Warum sich die Zahl ändert, wenn Sie nichts gelöscht haben

Apple sagt, die Kategorie variiert mit dem aktuellen Zustand des Macs. Ein Neustart lässt temporäre Dateien fallen. [Im abgesicherten Modus zu starten](https://support.apple.com/en-us/102624) leert manche System-Caches, die beim Arbeiten erneut erstellt werden. Snapshots altern von selbst aus. Die Leiste kann schrumpfen, ohne dass ein Bereiniger beteiligt ist, und sie kann am selben Tag wieder wachsen, weil eine App einen Cache neu aufgebaut oder Time Machine einen weiteren Snapshot genommen hat.

Ist die Zahl groß, öffnen Sie die Zeile, die zur Tabelle passt. Ändern Sie diese eine Sache. Lesen Sie die Leiste erneut, nachdem sie Zeit hatte, neu zu zählen. Die Neuzählung ist nicht sofort, und ein zweiter Anlauf bei „Systemdaten“ als einzelner Schaltfläche wird das nicht ändern.

## Quellen

- Apple, [Speichereinstellungen auf dem Mac ändern](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Systemdaten können nicht als Kategorie verwaltet werden. Dazu gehören Protokolle, Caches, VM-Dateien, Schriften, App-Support und Plug-ins, und sie ändern sich mit dem Zustand des Macs.
- Apple, [Speicherplatz auf dem Mac freigeben](https://support.apple.com/en-us/102624). Aktualisiert am 16. Oktober 2026. Systemdaten (oder Andere) ist alles, was nicht zu einer konkreteren Kategorie gehört. Der abgesicherte Modus leert manche System-Caches.
- Apple, [Über lokale Time-Machine-Snapshots](https://support.apple.com/en-us/102154). Aktualisiert am 6. Juli 2026. Ein Snapshot wird vor einem macOS-Update genommen.
- Apple, [Über die Spotlight-Indizierung](https://support.apple.com/en-us/102321). Aktualisiert am 25. August 2026. Die Indizierung läuft nach einem Softwareupdate erneut.
- Apple Community, [Systemdaten 700 GB nach Tahoe-26.2-Upgrade](https://discussions.apple.com/thread/256239409) und [Wie behebe ich, dass Systemdaten 150 GB belegen?](https://discussions.apple.com/thread/256265577). Einzelberichte, keine Umfrage.
- Apple, [Sicherungen Ihres iPhone, iPad oder iPod touch finden und verwalten](https://support.apple.com/en-us/108809). Aktualisiert am 20. Oktober 2026. Der MobileSync-Pfad und das Löschen einer Sicherung aus dem Finder. Eine gelöschte Sicherung kann nicht wiederhergestellt werden.
