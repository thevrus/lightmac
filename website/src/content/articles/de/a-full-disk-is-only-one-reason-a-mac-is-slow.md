---
title: Warum ist mein Mac langsam? Eine volle Festplatte ist nur ein Grund
description: Ein langsamer Mac hat eine Liste von Ursachen, und ein Bereiniger steht nicht darauf. So unterscheiden Sie eine volle Festplatte von Speicher Druck, Anmeldeelementen, Spotlight und einer virtuellen Maschine.
date: 2026-12-10
updated: 2026-12-11
---

Apple nennt fünf Gründe, warum ein Mac langsam läuft. Ein Bereiniger gehört nicht dazu. Zu wenig Platz auf der Startfestplatte, eine App, die mehr Speicher braucht, eine App, die nicht zu diesem Mac passt, offen gelassene Apps oder ein Problem mit der Festplatte. Das Leeren eines Caches gibt Festplattenplatz zurück. Die App baut den Cache beim nächsten Öffnen neu auf.

## Welcher Check passt zur Verlangsamung

Tun Sie eine Sache, die Sie wiederholen können: Öffnen Sie dasselbe Projekt, wechseln Sie dieselben Apps, laden Sie dieselbe Datei. Stimmen Sie dann ab, was Sie sehen.

| Was Sie bemerken | Schauen Sie hier | Was Apple Ihnen rät zu tun |
| --- | --- | --- |
| Der Speicher ist fast voll, und Speichern oder Installieren stockt | Systemeinstellungen, Allgemein, Speicher | Verschieben Sie Dateien auf eine andere Festplatte oder löschen Sie Dateien, die Sie nicht mehr brauchen |
| Das Wechseln von Apps stottert, und die Speichergrafik ist gelb oder rot | Aktivitätsanzeige, Speicher | Beenden Sie eine App, die Sie nicht verwenden. Rot bedeutet, der Mac braucht mehr RAM |
| Die erste Minute nach der Anmeldung ist der langsame Teil | Anmeldeelemente & Erweiterungen | Schalten Sie Elemente aus, die Sie nicht möchten. Halten Sie einmal Umschalt, um sich ohne sie anzumelden |
| Spotlight meldet „Wird indiziert“, und die Lüfter oder die Festplatte bleiben beschäftigt | Das Spotlight-Fenster (Befehl-Leertaste) | Lassen Sie es laufen. Auf einer großen Festplatte kann das Stunden oder Tage dauern |
| Ein Programm ist beschäftigt, und Docker oder eine andere virtuelle Maschine ist geöffnet | Aktivitätsanzeige, CPU | Beenden Sie dieses Programm, wenn Sie damit fertig sind |

Die Zeilen unten sind diese Checks, mit dem Teil, den ein Bereiniger nicht sehen kann.

## Verlangsamt eine volle Festplatte einen Mac?

Ja, wenn die Startfestplatte fast voll ist. [Apple stellt die Startfestplatte an erste Stelle.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) Wenn sie nicht genug freien Platz hat, verschieben Sie Dateien andernorts hin und löschen Sie, was Sie nicht mehr brauchen. Die Speichereinstellungen können auch anbieten, Dateien in iCloud zu behalten und auf große Dateien zu verweisen. Apple veröffentlicht keinen Prozentsatz, der als „genug“ gilt. Eine 256-GB-Festplatte und eine 2-TB-Festplatte sind nicht dasselbe Problem beim gleichen Füllstand.

Dies ist die eine Stelle, an der Platz und Geschwindigkeit aufeinandertreffen. [Swap ist Platz auf der Startfestplatte](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac), der genutzt wird, um Daten aus dem RAM heraus und wieder hinein zu bewegen. Ein Mac, dem sowohl Speicher als auch Festplattenplatz fehlen, hat keinen Ort, an dem er diese Daten ablegen kann. Platz zu schaffen, beschleunigt die Maschine dann tatsächlich, weil die Festplatte die Begrenzung war.

Leeren Sie den Papierkorb, wenn Sie auf diese Bytes zählen. Bis dahin [werden sie weiterhin verwendet.](https://support.apple.com/en-us/102624) Was Sie beim Schaffen dieses Platzes nicht löschen sollten, steht in [Was ein Mac-Bereiniger niemals löschen darf](/de/articles/what-a-mac-cleaner-must-never-delete/).

## Macht das Freigeben von RAM einen Mac schneller?

Nein. Apple sagt, freier Speicher macht einen Mac allein nicht schneller. Öffnen Sie die Aktivitätsanzeige, klicken Sie auf Speicher und lesen Sie die Grafik unten, bevor Sie irgendeine andere Zahl ansehen. [Apples Lesart:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Grün: Der Mac nutzt sein RAM effizient.
- Gelb: Er braucht möglicherweise irgendwann mehr RAM.
- Rot: Er braucht mehr RAM.

Dieselbe Anleitung sagt, freier oder ungenutzter Speicher macht den Computer allein nicht schneller. macOS erzielt seine Leistung, indem es den vorhandenen Speicher nutzt. Zwischengespeicherte Dateien sind Dateien, die in sonst ungenutztem Speicher gehalten werden, damit das erneute Öffnen einer App schneller geht. Sie bleiben, bis etwas sie überschreibt.

Ein Dienstprogramm, das „RAM freigibt“, wirft diese zwischengespeicherten Dateien weg. Die Zahl steigt. Der nächste Start bezahlt den Preis, den Apple vermeiden wollte. Beenden Sie die App, die tatsächlich groß ist. Bleibt der Druck für die Arbeit, die Sie jeden Tag tun, rot, braucht der Mac mehr Speicher oder weniger Arbeit auf einmal. Auf Apple Silicon können Sie RAM im Allgemeinen nicht später hinzufügen. Apples Seite rät, Option zu halten, Systeminformationen zu öffnen, auf Speicher zu klicken und „Erweiterbarer Speicher“ zu lesen.

Der Bildschirm „Mein Mac“ von LightMac nutzt dasselbe Kernel-Signal, in drei Worten. Normal: reichlich Platz für die geöffneten Apps. Beschäftigt: macOS quetscht den Speicher, um mitzukommen, und es gibt noch nichts zu tun. Eng: Apps können sich verlangsamen, und das Schließen einiger hilft. Es leert den Speicher nicht für Sie.

## Warum ist mein Mac direkt nach der Anmeldung langsam?

Ein Mac, der eine Minute lang langsam ist und dann in Ordnung, öffnet oft noch, was Sie ihn zu öffnen gebeten haben. Anmeldeelemente sind Apps, Dokumente, Ordner und Server. Aktivität von Apps im Hintergrund ist die Liste der Apps, die arbeiten dürfen, während sie nicht geöffnet sind: nach Updates suchen, synchronisieren.

Beide Listen stehen in den Systemeinstellungen, Allgemein, [Anmeldeelemente & Erweiterungen.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Entfernen Sie ein Anmeldeelement, indem Sie es auswählen und auf die Entfernen-Schaltfläche klicken. Um eine Anmeldung ohne sie alle zu testen, [halten Sie Umschalt](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac), während Sie auf „Anmelden“ klicken, oder halten Sie Umschalt durch den Start-Fortschrittsbalken, wenn Sie nie das Anmeldefenster sehen. Lassen Sie Umschalt los, wenn der Schreibtisch erscheint. Dieses Überspringen gilt für eine Anmeldung. Es ändert die Liste nicht. Launch Agents, Daemons und Überreste gelöschter Apps sind eine separate Liste, in [Was außer Apple mit Ihrem Mac startet](/de/articles/what-starts-with-your-mac-besides-apple/).

LightMac kann anzeigen, was mit dem Mac startet, einschließlich Überreste von Apps, die Sie bereits entfernt haben. Die Liste ist schreibgeschützt. Ein Element auszuschalten ist weiterhin jener Bildschirm in den Systemeinstellungen.

## Verlangsamt die Spotlight-Indizierung meinen Mac?

Spotlight baut einen privaten Index auf dem Mac auf. [Apples Seite](https://support.apple.com/en-us/102321), aktualisiert am 25. August 2026, sagt, die Indizierung läuft, wenn Sie den Mac zum ersten Mal einrichten, nach einem Softwareupdate und wenn sich Daten ändern: eine neue App, neue Mails, neue Nachrichten. Bei vielen Daten kann das Stunden oder Tage dauern. Spätere Aktualisierungen gehen schneller. Sie endet früher, wenn Sie den Mac nicht verwenden, er am Netz hängt und er per WLAN oder Ethernet verbunden ist.

Währenddessen drücken Sie Befehl-Leertaste. Eine Indizierungszeile oben im Spotlight-Fenster bedeutet, dies ist die Aufgabe. Lassen Sie es laufen.

Ein Ordner, der sich den ganzen Tag ändert, hält den Index in Aktualisierung, weil Apple sagt, der Index aktualisiert sich, wenn sich Daten ändern. Build-Ausgaben und Abhängigkeitsordner sind solche Ordner. Was zurückkommt und was nicht, steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/). Die Verlangsamung gehört zur Arbeit, die sie neu schreibt, nicht zu einem Cache, den Sie wegwerfen können.

Die ersten Minuten nach der Anmeldung sind leicht falsch zu deuten. Howard Oakley protokollierte die Spotlight-Prozesse etwa 11 Minuten nach der Anmeldung auf einem Mac mini M4 Pro mit macOS 26.2 am 10. Februar 2026 und fand die beschäftigte Phase größtenteils auf den Effizienz-Kernen, mit den täglichen XProtect-Scans und einem anfänglichen Time-Machine-Backup im selben Fenster. [Seine Notizen sind hier.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) Ein Ausbruch von `mdworker` direkt nach Ihrer Anmeldung ist für sich allein kein defekter Index.

## Verlangsamt Docker einen Mac?

Das kann es, während seine virtuelle Maschine läuft. Docker Desktop auf einem Mac führt Container in einer Linux-VM aus. [Seine Einstellungen](https://docs.docker.com/desktop/settings-and-maintenance/settings/) setzen diese VM standardmäßig auf die Hälfte des Mac-Speichers. Die Aktivitätsanzeige zeigt dann einen Prozess für den ganzen Gast. Sie sehen die Datenbank darin nicht als eigene Zeile.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) ist standardmäßig an. Nachdem eine Zeit lang keine Container gelaufen sind (5 Minuten, wenn Sie es nicht geändert haben), stoppt Docker die VM. Docker sagt, das senkt die Host-CPU- und Speichernutzung um 2 GB oder mehr. Ein Mondsymbol am Docker-Status-Icon bedeutet, die VM ist gestoppt. Befehle, die einen Container starten, wecken sie, und der erste braucht etwa 3 bis 10 Sekunden.

Wenn Resource Saver aus ist oder ein Container noch läuft, bleibt die VM oben und der Mac gibt diesen Speicher aus, ob Sie zu Docker schauen oder nicht. Beenden Sie Docker Desktop, wenn die Arbeit getan ist. Das ist die Geschwindigkeitslösung. Das Disk-Image von Docker zu löschen ist eine andere, zerstörerische Handlung: [Dockers Mac-FAQ](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) sagt, die Senkung der maximalen Größe des Disk-Images löscht das Image und damit jeden Container und jedes Image. Andere Tools melden ebenfalls die maximale Größe dieser Datei, nicht den genutzten Platz. Wie diese Speicherzahlen auseinandergehen, steht in [Warum Mac-Speicherzahlen nach dem Löschen von Dateien nicht übereinstimmen](/de/articles/why-mac-storage-numbers-disagree/).

## Macht das Bereinigen eines Macs ihn schneller?

Nur, wenn die Festplatte zu voll war. Eine Bereinigung gibt Festplattenplatz zurück, wenn die Dateien echte Caches, alte Protokolle oder Installer waren, die Sie erneut herunterladen können. Sie gibt Geschwindigkeit nur in dem oben genannten Fall zurück, in dem die Startfestplatte zu voll zum Arbeiten war. Ein Mac mit halb leerer Festplatte und roter Speichergrafik wird nicht schneller, weil ein Bereiniger `~/Library/Caches` gelöscht hat. Er bekommt einen langsameren nächsten Start der Apps, deren Caches Sie entfernt haben.

Finden Sie heraus, welche Zeile in der Tabelle zum Mac vor Ihnen passt. Ändern Sie diese eine Sache. Wiederholen Sie dieselbe Aufgabe. Wenn sich nichts geändert hat, war diese Zeile die falsche Ursache.

## Quellen

- Apple, [Wenn Ihr Mac langsam läuft](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [Speichernutzung in der Aktivitätsanzeige ansehen](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). Swap, zwischengespeicherte Dateien und die Speicherdruck-Grafik.
- Apple, [Prüfen, ob Ihr Mac mehr RAM braucht](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Grün, gelb und rot, und der Hinweis, dass freier Speicher allein keinen schnelleren Mac bedeutet.
- Apple, [Speicherplatz auf dem Mac freigeben](https://support.apple.com/en-us/102624). Aktualisiert am 16. Oktober 2026.
- Apple, [Anmeldeelemente & Erweiterungen](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Elemente beim Anmelden automatisch öffnen](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Das Überspringen mit der Umschalt-Taste.
- Apple, [Über die Spotlight-Indizierung](https://support.apple.com/en-us/102321). Aktualisiert am 25. August 2026.
- Howard Oakley, [Im Hintergrund: Spotlight-Indizierung](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10. Februar 2026.
- Docker Docs, [Ihre Docker-Desktop-Einstellungen ändern](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Die Speichergrenze ist standardmäßig der halbe Host-Speicher.
- Docker Docs, [Resource-Saver-Modus](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Docker Docs, [FAQs zu Docker Desktop für Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Das Disk-Image und was die Senkung seiner maximalen Größe löscht.
