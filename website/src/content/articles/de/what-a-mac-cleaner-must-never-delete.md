---
title: Was ein Mac-Bereiniger niemals löschen darf
description: Ein Mac-Bereiniger sollte jede Datei benennen, sagen, wem sie gehört, und sie in den Papierkorb verschieben. Fotos, Schlüssel, Mails und eine als Cache verkleidete Datenbank bleiben.
date: 2026-12-10
updated: 2026-12-24
---

Fotos, Mails, Schlüssel und Passwortspeicher sind kein Müll. Ein Ordner namens Cache ist kein Cache, wenn er eine Datenbank enthält. Der Test ist langweilig: Der Bereiniger muss die Datei benennen und sagen, wem sie gehört. Eine Gigabyte-Zahl ohne Pfad daneben ist kein Grund, irgendetwas zu löschen. Entfernte Dateien gehen in den Papierkorb.

## Dateien, die ein Bereiniger ablehnen muss

Apples eigene Speicheranleitung zieht die Linie. Systemdaten sind eine Restzeile: Protokolle, Caches, Virtual-Memory-Dateien, Schriften, App-Support-Dateien, Plug-ins. [Sie können diese Kategorie nicht verwalten.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Sie verwalten Ihre eigenen Dateien im Finder oder in der App, die sie erstellt hat. Ein Bereiniger, der „Systemdaten“ als einen angehakten Klumpen anbietet, ist bereits über dieser Linie, weil er Ihnen nicht sagen kann, welche Datei er meint. Die Karte dieser Zeile steht in [Was Systemdaten auf Ihrem Mac sind und wie Sie sie verkleinern](/de/articles/what-system-data-on-your-mac-is-made-of/).

Der Papierkorb ist eine andere Regel, aus Apples Speicherartikel statt aus dem Absatz zu Systemdaten. Eine Datei dorthin zu verschieben [gibt den Platz nicht frei](https://support.apple.com/en-us/102624), bis Sie ihn leeren. Ärgerlich, wenn Sie die Gigabyte jetzt wollten. Es ist auch der Grund, warum Sie die Datei zurücklegen können. Ein Tool, das direkt löscht, kann den Platz sofort beanspruchen, und dann gibt es nichts wiederherzustellen.

Diese bleiben, selbst wenn ein Scan sie gefunden hat. Die Liste ist die, die LightMacs Entfernungs-Schutz verwendet. Sie wird geprüft, wenn der Plan erstellt wird, und erneut unmittelbar bevor etwas verschoben wird. Hat sich die Datei dazwischen geändert, bleibt sie. Lässt sich die Liste der offenen Dateien nicht lesen, bewegt sich nichts.

| Lassen Sie dies in Ruhe | Warum |
| --- | --- |
| Dokumente, Schreibtisch, Bilder, Musik, Filme, Öffentlich | Das sind Ihre Dateien. Ein Bereiniger, der sie anbietet, zielt auf das Falsche. |
| Foto-, Musik-, TV- und iMovie-Mediatheken, wo immer sie liegen | Eine `.photoslibrary` ist die Mediathek, selbst wenn sie nicht in Bilder liegt. |
| Mail, Nachrichten, Kalender, Kontakte und Kontodaten | Sie liegen unter `~/Library` und sehen technisch aus. Sie sind die Mails und die Nachrichten. |
| Schlüsselbunde, `~/.ssh`, `~/.gnupg`, Passwortspeicher, `~/.aws`, `~/.kube` | So melden Sie sich an. Sie zu verlieren ist kein Cache-Neuaufbau. |
| iPhone- und iPad-Sicherungen | `~/Library/Application Support/MobileSync` ist eine Kopie des Telefons. |
| iCloud Drive und Cloud-Speicher | Diese Ordner sind das, was macOS synchronisiert. |
| Browser-Profile | Verlauf, gespeicherte Anmeldungen, Lesezeichen. Darin sind nur Ordner, die tatsächlich Caches sind (Cache, Code Cache, GPUCache und der Service-Worker-Cache), ein fairer Spielraum. |
| Der Papierkorb | Ihn zu leeren ist eine separate Entscheidung. Eine Bereinigung darf das nicht entscheiden. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | Das ist macOS. |

Alles außerhalb Ihres Home-Ordners, einschließlich `/Library` und `/Applications`, ist ebenfalls außerhalb einer Bereinigung mit einem Klick. Die einzige Ausnahme sind Ihre eigenen temporären Dateien, die macOS in `/var/folders` ablegt. Eine App zu deinstallieren ist eine andere Aufgabe, und sie muss dennoch jeden Überrest benennen.

## Ist es sicher, ~/Library/Caches zu löschen?

Ja, für eine App, die nicht läuft. `~/Library/Caches` ist wirklich ein Cache. Apple behandelt ihn so, und eine App soll seinen Verlust überleben. Der erste Start danach ist langsamer. Das ist der ganze Preis. Sie haben Festplattenplatz gegen eine Wartezeit getauscht. Apples Seite zu einem langsamen Mac führt eine volle Festplatte, Speicher, eine App, die nicht zur Maschine passt, offen gelassene Apps und das Festplattendienstprogramm auf. [Ein Bereiniger steht nicht auf der Liste.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` ist anders. Apps halten dort Datenbanken. Ein Ordner mit „Cache“ im Namen, der neben einer SQLite-Datei, einer Realm-Datei, einer KeePass-Datenbank (`.kdbx`) oder einer LevelDB-Tabelle (`.ldb`, so speichern viele Electron-Apps ihre eigenen Daten) liegt, ist wegen des Namens nicht sicher zu fegen.

LightMac überlässt diesen Ordner Ihrer Entscheidung. Er wird angezeigt. Er ist nicht angehakt. Kann der Scan den ganzen Ordner nicht lesen oder ist der Ordner zu groß, um die Prüfung zu beenden, passiert dasselbe: Er bleibt unmarkiert. „Wahrscheinlich in Ordnung“ zu raten ist die Art, wie ein Mail-Speicher oder ein Chat-Verlauf als Müll bezeichnet wird.

Disk-Images und Installer-Pakete bekommen dieselbe Behandlung, wenn sie außerhalb von `~/Library` liegen: `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw` und der Rest. Ein Paket kann ein Download sein, den Sie erneut abrufen können. Es kann auch die einzige Kopie von etwas sein, das Sie gebaut haben. Die Bereinigung mit einem Klick darf das nicht entscheiden.

Zwei weitere, denen man auf einem Entwickler-Mac begegnet und die nicht in denselben Klick gehören. Ein Projektordner mit uncommitteten Git-Änderungen bleibt zur Auswahl durch Sie. Ebenso lokale KI-Modelle (Ollama, LM Studio, ein Hugging-Face-Cache). Sie sind groß, sie können erneut heruntergeladen werden, und sie sind trotzdem keine Protokolle. Alte `node_modules`-Bäume sind eine separate Liste mit eigener Schaltfläche, weil eine fehlende Lockfile bedeutet, dass sie möglicherweise nicht zurückkommen.

## Woran erkenne ich, ob ein Mac-Bereiniger sicher ist?

Schauen Sie auf eine Zeile.

Ein Pfad, den Sie erkennen, ist ein Anfang. Ein Grund ist die nächste Zeile: ein Cache, der wieder wächst, ein Installer für eine App, die Sie bereits haben, ein Überrest einer verschwundenen App. „Systemmüll“ und „200 GB Unordnung“ sind keine Gründe. Sie sind die Kategorie, von der Apple Ihnen bereits sagte, sie nicht als Kategorie zu verwalten.

Nichts auf dieser Liste sollte für Sie angehakt sein, wenn sein Verlust echte Daten kosten würde. Protokolle, temporäre Dateien und Caches, für die nichts neu aufgebaut werden muss, können es sein. Dateien, die Sie vielleicht noch möchten, können es nicht. LightMacs Bereinigung mit einem Klick nimmt ungenutzte Elemente, und die App hakt außerdem kürzlich verwendete Caches an, die von selbst zurückkommen. Prüfungselemente stehen auf einer zweiten Liste. Sie öffnen sie. Sie haken sie an. Die Schaltfläche, die Sie bereits gedrückt haben, umfasst sie nicht.

Schauen Sie dann, wohin die Datei geht. Der Papierkorb mit einer Möglichkeit, sie zurückzulegen, ist das Minimum.

Einen echten Cache zu leeren gibt Ihnen Festplattenplatz zurück. Die App verbringt dann Zeit damit, diesen Cache wieder aufzubauen. Sie macht den Mac nicht schneller. Ist die Maschine langsam und die Festplatte halb leer, ist die Ursache einer der Checks in [Warum ist mein Mac langsam?](/de/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Quellen

- Apple, [Speichereinstellungen auf dem Mac ändern](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Systemdaten „können nicht verwaltet werden“ als Kategorie.
- Apple, [Speicherplatz auf dem Mac freigeben](https://support.apple.com/en-us/102624). Aktualisiert am 16. Oktober 2026. Der Papierkorb hält die Bytes, bis Sie ihn leeren.
- Apple, [Wenn Ihr Mac langsam läuft](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
