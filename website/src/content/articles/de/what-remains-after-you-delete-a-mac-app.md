---
title: Was nach dem Löschen einer Mac-App zurückbleibt
description: Eine Mac-App in den Papierkorb zu ziehen entfernt die App. Einstellungen, Support-Dateien, Anmeldeelemente und eine Homebrew-Aufzeichnung können bleiben. Hier ist, was zuerst zu prüfen ist.
date: 2026-12-10
updated: 2026-12-24
---

Eine Mac-App in den Papierkorb zu ziehen entfernt die App. [Apple sagt](https://support.apple.com/en-us/102610), ein Deinstallierer, der mit der App kam, sei besser, weil er auch Anmeldeelemente und andernorts gespeicherte Dateien entfernen kann. Ohne einen bleiben Einstellungen, Support-Dateien und manchmal eine Aufzeichnung des Paketmanagers zurück. Ein Ordner, der nur den Namen der App teilt, kann zu einer anderen App gehören.

## Deinstalliert das Ziehen einer App in den Papierkorb sie?

Beenden Sie die App zuerst. Kam sie mit einem Deinstallierer oder einem Deinstallationsbefehl in der App, sagt [Apples Seite](https://support.apple.com/en-us/102610) (aktualisiert am 8. Juni 2026), diesen zu verwenden. Er ist der Weg, der von Anmeldeelementen, Erweiterungen und außerhalb der App gehaltenen Daten weiß.

Gibt es keinen Deinstallierer, ziehen Sie die App in den Papierkorb oder wählen Sie „Ablage > In Papierkorb bewegen“. Das entfernt die App. Es entfernt keine Dokumente, die Sie damit erstellt haben, und es kündigt kein Abonnement, das Sie darin gekauft haben. Der Festplattenplatz kommt zurück, wenn Sie den Papierkorb leeren, was ein separater Schritt ist. Bis dahin können Sie die App zurücklegen.

Apps, die macOS braucht, einschließlich Mail, Musik und der anderen, die Apple auflistet, können so nicht entfernt werden. Ebenso wenig alles im Systemordner.

## Wo hinterlassen Mac-Apps Dateien?

macOS erwartet, dass eine App ihre Arbeitsdateien außerhalb der App selbst unter `~/Library` hält. Ist die App fort, sind diese Ordner immer noch da:

| Ordner | Was üblicherweise darin ist | Bevor Sie ihn entfernen |
| --- | --- | --- |
| `Caches` | Dateien, die die App neu aufbauen kann | Vernünftig, sobald Sie sicher sind, dass Sie sie morgen nicht neu installieren |
| `Preferences` | Eine `.plist` mit der Bundle-ID der App benannt | Ihre Einstellungen. Fort bedeutet, die nächste Installation beginnt sauber |
| `Application Support` | Datenbanken, Downloads und manchmal die einzige Kopie Ihrer Arbeit | Öffnen Sie ihn. Entfernen Sie den Ordner nicht, weil der Name richtig aussieht |
| `Containers` | Die privaten Dateien einer gesandboxten App | Stimmen Sie mit der Bundle-ID ab, nicht mit einem kurzen Namen |
| `Group Containers` | Dateien, die von mehreren Apps eines Entwicklers geteilt werden | Lassen Sie ihn, wenn Sie eine dieser Apps noch nutzen |
| `LaunchAgents` | Ein Helfer, der noch bei der Anmeldung starten kann | Die App ist fort. Der Helfer vielleicht nicht |
| `Logs`, „Gespeicherter Anwendungszustand“ | Kleine Diagnose-Dateien und Fensterpositionen | Geringe Einsätze. Benennen Sie dennoch die Datei, bevor sie sich bewegt |

Die Bundle-ID ist der verlässliche Name. Die von Spotify ist `com.spotify.client`, nicht „Spotify“. Eine Suche nach dem kurzen Namen findet auch Ordner, die diese Buchstaben lediglich enthalten.

## Ein kurzer Name nimmt die falsche App

macOS hält keine Liste, welche Dateien zu welcher App gehören. Abgleicher vergleichen Namen und Bundle-IDs, und dieser Vergleich scheitert auf gewöhnliche Weise.

In einem [Thread vom 18. Dezember 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) darüber, welcher Deinstallierer am meisten entfernt, schrieb jemand, das Entfernen von Zed, dem Editor, habe auch Dateien für Zen, den Browser, aufgenommen. Die Namen unterscheiden sich um einen Buchstaben. Mehr Übereinstimmungen bedeuten mehr Chancen, einen Nachbarn zu nehmen.

LightMac hält eine Zuverlässigkeit an jedem Überrest fest und hält eine Datei zurück, wenn eine andere installierte App sie noch nutzt. Eine geteilte Datei wird angezeigt. Sie ist nicht angehakt. Ein Group Container, den eine zweite App desselben Entwicklers noch braucht, ist solch eine Datei.

## Warum führt Homebrew eine App noch auf, die ich gelöscht habe?

Haben Sie die App mit Homebrew installiert, hinterlässt ihr Ziehen in den Papierkorb Homebrews eigene Aufzeichnung, üblicherweise unter `Caskroom`. Solange dieser Ordner bleibt, zeigt `brew list --cask` die App weiterhin, und ein Link im Bin-Verzeichnis kann auf eine Datei zeigen, die nicht mehr da ist.

Diese Aufzeichnung gehört nur dann mit der App in den Papierkorb, wenn sie allein dieser App gehört. Hat der Cask auch eine App installiert, die Sie noch nutzen, bleibt die Aufzeichnung. LightMac folgt dieser Teilung. Es bietet den Caskroom-Ordner an, wenn Beleg, Links und App-Pfad alle diese App und sonst nichts benennen, und es hält den Ordner zurück, wenn eine Geschwister-App noch installiert ist. Es führt kein `brew uninstall --zap` aus. Dieser Befehl löscht für immer, am Papierkorb vorbei und an Dateien vorbei, die zurückgehalten wurden, weil eine andere App sie noch brauchte.

`brew list --cask` liest nur. Es ist der Check, nicht die Bereinigung.

## Was an einer Zeile zu prüfen ist

Vier Fragen, der Reihe nach.

Der Pfad benennt die Bundle-ID dieser App oder einen Ordner, der eindeutig nur ihrer ist. Ein kurzer Name oder `Contents` genügt nicht.

Keine andere installierte App nutzt den Ordner. Group Container und eine zweite App desselben Installers fallen hier durch.

Die Datei ist nicht Ihre Arbeit im Namen der App. Eine Datenbank in Application Support kann die einzige Kopie einer Mediathek sein. Dieser Fall steht in [Was ein Mac-Bereiniger niemals löschen darf](/de/articles/what-a-mac-cleaner-must-never-delete/).

Sie geht in den Papierkorb, nicht direkt von der Festplatte. Sie leeren den Papierkorb später, nachdem die anderen Apps gestartet sind.

Zurückgelassene Anmeldeelemente sind dieselben Überreste in einer anderen Liste. Wie Sie sehen, was noch mit dem Mac startet, steht in [Was außer Apple mit Ihrem Mac startet](/de/articles/what-starts-with-your-mac-besides-apple/).

## Quellen

- Apple, [Apps auf dem Mac löschen oder deinstallieren](https://support.apple.com/en-us/102610). Aktualisiert am 8. Juni 2026. Nutzen Sie den eigenen Deinstallierer der App, wenn sie einen hat. Eine App in den Papierkorb zu ziehen entfernt keine Dokumente, die Sie erstellt haben, und kündigt kein Abonnement.
- r/macapps, [Welcher Deinstallierer entfernt die meisten Dateien, 18. Dezember 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Das Entfernen von Zed nahm auch Zen auf.
