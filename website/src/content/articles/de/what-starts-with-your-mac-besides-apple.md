---
title: Was außer Apple mit Ihrem Mac startet
description: Eine langsame erste Minute sind oft Apps, die Sie zu öffnen gebeten haben. Hier ist, wie Sie ein Anmeldeelement von einem Überrest unterscheiden und was LightMac nicht ausschaltet.
date: 2026-12-10
updated: 2026-12-11
---

Ein Mac, der eine Minute lang langsam ist und dann in Ordnung, öffnet oft noch, was Sie ihn zu öffnen gebeten haben. Apple hält zwei Listen: Elemente, die bei der Anmeldung öffnen, und Apps, die arbeiten dürfen, während sie geschlossen sind. Ein dritter Satz, Launch Agents und Daemons, erscheint auf keiner der beiden Listen. Manche davon sind Überreste von Apps, die Sie bereits gelöscht haben.

## Wie sehe ich, was auf einem Mac bei der Anmeldung öffnet?

Öffnen Sie Systemeinstellungen, Allgemein, [Anmeldeelemente & Erweiterungen](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).

„Beim Anmelden öffnen“ sind Apps, Dokumente, Ordner und Server, die sich bei Ihrer Anmeldung öffnen. Entfernen Sie eines, indem Sie es auswählen. „Aktivität von Apps im Hintergrund“ ist der Schalter für Arbeit, die eine App tut, während sie nicht geöffnet ist, etwa nach Updates suchen oder synchronisieren. Das sind verschiedene Aufgaben. Eine App kann in „Beim Anmelden öffnen“ fehlen und dennoch im Hintergrund laufen.

Um den Mac ohne sie alle zu sehen, einmalig, [halten Sie Umschalt](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac), während Sie auf „Anmelden“ klicken, oder halten Sie Umschalt durch den Start-Fortschrittsbalken, wenn Sie nie das Anmeldefenster sehen. Lassen Sie Umschalt los, wenn der Schreibtisch erscheint. Diese Anmeldung überspringt die Liste. Sie ändert sie nicht. Ist diese Anmeldung schnell und die nächste wieder langsam, ist die Liste die Ursache. Der Rest eines langsamen Macs, wenn die Festplatte nicht das Problem ist, steht in [Warum ist mein Mac langsam?](/de/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Warum startet eine gelöschte App noch bei der Anmeldung?

Eine App zu löschen, löscht nicht immer den Helfer, den sie registriert hat. Der Helfer ist eine kleine Plist. Ihre liegen in `~/Library/LaunchAgents`. Solche für jeden Benutzer liegen in `/Library/LaunchAgents`. Solche, die mit der Maschine als System starten, liegen in `/Library/LaunchDaemons`.

Ein Überrest ist der Fall, in dem das Programm, auf das diese Plist zeigt, fort ist und die App, in der sie saß, nicht installiert ist. Sie kann noch zum Starten aufgefordert werden. Sie kann die Aufgabe nicht tun. Diese sind die ersten, die auszuschalten sind, dann mit dem Rest dieser App zu entfernen. Wie die anderen Dateien der App den Papierkorb überleben, steht in [Was nach dem Löschen einer Mac-App zurückbleibt](/de/articles/what-remains-after-you-delete-a-mac-app/).

Manche Plists starten erneut, wann immer sie stoppen (`KeepAlive`), oder auf einem Timer oder wenn sich eine Datei ändert. Diese kosten mehr als ein Element, das einmal bei der Anmeldung läuft und beendet. Die Aufzeichnung sagt, welches. Lesen Sie sie, bevor Sie entscheiden, das Element ruhe.

## Was LightMac aufführt und was es den Systemeinstellungen überlässt

„Startet mit Ihrem Mac“, in „Mein Mac“, liest die drei Ordner oben und überspringt alles von Apple selbst. `/System/Library` wird nie gelesen. Die Liste ist nach App gruppiert, Überreste zuerst. Jede Zeile sagt, was sie ist, wann sie läuft, und den Pfad der Aufzeichnung.

Sie schaltet nichts aus und löscht die Plist nicht. Die eine Schaltfläche öffnet Anmeldeelemente in den Systemeinstellungen, wo macOS Ihnen erlaubt, die Liste zu ändern.

macOS’ eigene Liste der Anmeldeelemente verlangt zum Lesen ein Administrator-Passwort. LightMac verlangt dieses Passwort nie, also wird jene Liste als nicht gelesen benannt, und Sie nutzen dafür die Systemeinstellungen. Aufzeichnungen, die die Dateiberechtigungen geschlossen halten, werden ebenfalls benannt und in Ruhe gelassen.

## Was Sie nicht ausschalten sollten

Apples eigene Elemente stehen nicht auf LightMacs Liste und sind nicht das, womit man experimentiert. Ein Helfer, dessen App Sie noch nutzen und deren Aufgabe Sie erkennen (eine Synchronisierung, ein Menüleisten-Tool, das Sie jeden Tag öffnen), bleibt. Schalten Sie ein Element aus, das Sie nicht erkennen, melden Sie sich ab und wieder an und sehen Sie, ob Sie es vermissen. Dann das nächste. Ein Haufen auf einmal umgelegter Schalter lässt Sie nicht mehr sagen können, welchen der Mac brauchte.

Ist das Programm bereits fort, löscht das Ausschalten des Elements die Plist nicht. Diese Datei zu entfernen gehört zum Rest der deinstallierten App und geht in den Papierkorb, nicht direkt von der Festplatte.

## Quellen

- Apple, [Anmeldeelemente & Erweiterungen](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). „Beim Anmelden öffnen“ und „Aktivität von Apps im Hintergrund“.
- Apple, [Elemente beim Anmelden automatisch öffnen](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Das Überspringen mit der Umschalt-Taste gilt für eine Anmeldung.
