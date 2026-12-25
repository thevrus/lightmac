---
title: "Kann ich Xcode-Simulatoren löschen? Geräte gegen Runtimes, sicher"
description: Ja, aber zwei verschiedene Dinge verbergen sich unter einem Namen. Geräte halten Ihre Test-Apps und -Daten. Runtimes sind die großen OS-Images, und Xcode kann sie erneut herunterladen.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: Meist. Eine Runtime ist ein Download, den Sie erneut abrufen können. Ein Gerät hält Apps und Daten, die Sie darauf gelegt haben, und diese kommen nicht zurück.
comesBack: Eine Runtime lädt aus Xcode erneut herunter. Ein gelöschtes Gerät kann leer neu erstellt werden. Seine Apps und Daten sind fort.
lightmac: Die Bereinigung mit einem Klick nimmt nur einen Simulator, dessen Runtime entfernt wurde, da er nicht mehr starten kann. Jeder andere Simulator wartet auf Sie.
measured: 23 GB in CoreSimulator/Devices über 6 Simulatoren auf 2 Runtimes (iOS 26.5 und iOS 27.0); der größte Simulator ist 6,07 GB und der kleinste 2,35 GB, auf Xcode 27.3 (Dezember 2026)
---

Ja, Sie können Simulatoren löschen, aber „Simulator“ bedeutet zwei Dinge, und sie verhalten sich unterschiedlich. Eine Runtime ist das Betriebssystem-Image, und Xcode lädt es erneut herunter, wann immer Sie es verlangen. Ein Gerät ist ein simuliertes Telefon mit seinen eigenen Apps und Daten. Ein Gerät zu löschen ist näher am Wischen eines Telefons als am Leeren eines Caches.

## Was ist der Unterschied zwischen einem Simulator-Gerät und einer Runtime?

Eine Runtime ist das System selbst (iOS oder watchOS, tvOS, visionOS). Ein Gerät ist ein Modell, etwa ein iPhone, eingerichtet, um auf einer Runtime zu laufen.

| | Gerät | Runtime |
| --- | --- | --- |
| Was es ist | Ein simuliertes Telefon, mit seinen Apps, Einstellungen und Dateien | Das OS-Image, von dem das Gerät startet |
| Wo | `~/Library/Developer/CoreSimulator/Devices`, ein Ordner pro Gerät | Wird von Xcode verwaltet, nicht in jenem Ordner |
| Verloren bei Löschen | Ihre Test-Apps und deren Daten | Nichts in der Runtime. Darauf gebaute Geräte hören auf zu starten, bis Sie sie neu installieren, und LightMacs „Bereinigen“ nimmt sie dann |
| Entfernen mit | Device Hub oder `simctl delete` | Xcode > Einstellungen > Komponenten oder `simctl runtime delete` |

Auf einem unserer Macs war der Ordner Devices 23 GB über 6 Simulatoren auf 2 Runtimes. Der größte Simulator war 6,07 GB und der kleinste 2,35 GB. `xcrun simctl runtime list` zeigte die zwei Runtimes als separate Disk-Images, also umfassten diese 23 GB sie nicht.

## Wie lösche ich ungenutzte Runtimes?

Wählen Sie in Xcode Xcode > Einstellungen und klicken Sie auf Komponenten. [Apples Dokumentation](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) sagt, Xcode zeige jede installierte Komponente mit dem rückgewinnbaren Speicher. Klicken Sie unter „Andere installierte Plattformen“ auf die Info-Schaltfläche neben einer Runtime und klicken Sie auf Löschen. Um eine zurückzubekommen, nutzen Sie die Schaltfläche „Holen“ oder „Plattformen hinzufügen“ für ein älteres Release.

Listen Sie aus dem Terminal zuerst auf. Auflisten liest nur:

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` zeigt die Lösch-Optionen: eine bestimmte Runtime, `--notUsedSinceDays <days>`, `--unusable` oder `--outdated`. Es hat auch `--dry-run`, das ausgibt, was gelöscht würde, und nichts löscht. Führen Sie das zuerst aus.

## Was tut simctl delete unavailable?

Es löscht Simulator-Geräte, die das aktuelle Xcode nicht ausführen kann. `xcrun simctl help delete` beschreibt es als Löschen von „Geräten, die nicht vom aktuellen Xcode SDK unterstützt werden“. Entfernen Sie eine Runtime, bleiben die darauf gebauten Geräte ohne Startmöglichkeit zurück, und dieser Befehl räumt sie weg.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

Der erste Befehl zeigt, welche Geräte als nicht verfügbar markiert sind. Derselbe Hilfetext führt zwei weitere Formen auf. `unused-default` entfernt Standard-Geräte, die nie genutzt wurden, und `all` entfernt jedes Gerät. Ein so gelöschtes Gerät ist fort. Seine Apps und Daten kommen nicht zurück.

## Ist es sicher, ein Simulator-Gerät zu löschen?

Es ist sicher für Ihren Mac und für Ihren Quellcode. Nichts in einem Gerät ist Quellcode. Was Sie verlieren, ist, was immer Sie darauf eingerichtet haben: ein angemeldetes Test-Konto, eine von Hand gefüllte Datenbank, ein geseedeter App-Zustand. Bauen Sie das aus einem Skript neu auf, kostet das Löschen nichts. Tun Sie es nicht, behalten Sie das Gerät.

Sie können jederzeit ein neues erstellen. Der Device Hub, den Apple unter [Simulierte und physische Geräte verwalten](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) dokumentiert, erstellt einen Simulator für jede installierte Runtime, oder `xcrun simctl create <name> <device type> [<runtime>]` tut dasselbe. Das neue Gerät beginnt leer.

Ziehen Sie den CoreSimulator-Ordner nicht von Hand in den Papierkorb. Xcode und `simctl` halten eine Liste von Geräten, und ein hinter ihrem Rücken entfernter Ordner hinterlässt Einträge, die ins Nichts zeigen.

## Was LightMac mit Simulatoren tut

LightMac behandelt ein Simulator-Gerät als kalt, und seine Bereinigung mit einem Klick nimmt eines nur, wenn seine Runtime entfernt wurde, sodass es nicht mehr starten kann. Jedes andere Gerät wartet auf Ihre Auswahl, weil es Apps und Daten enthalten kann, die Sie möchten. Ein von LightMac entferntes Gerät geht in den Papierkorb, und Rückgängig legt es zurück.

Kleinere Simulator-Dateien sind einfacher Cache. Der Ordner `data/tmp` jedes Geräts und `~/Library/Logs/CoreSimulator` sind Müll. `CoreSimulator/Caches`, die Playground-Simulatoren in `~/Library/Developer/XCPGDevices` und die SwiftUI-Vorschau-Simulatoren in `~/Library/Developer/Xcode/UserData/Previews` sind Caches, die „Bereinigen“ in der App nimmt, auch kürzlich verwendete. Der Befehl `clm` wartet, bis sie 3 Tage ungenutzt waren. Ein Simulator dieser Runtime baut seinen Cache beim nächsten Start neu auf. Die vollständige Liste steht in [Was LightMac bereinigt](/de/safety/).

Die benachbarten Xcode-Ordner folgen anderen Regeln. [DerivedData](/de/folders/xcode-deriveddata/) ist Build-Ausgabe, die beim nächsten Build zurückkommt, und [Geräteunterstützung](/de/folders/xcode-device-support/) kommt zurück, wenn ein Gerät mit dieser OS-Version verbunden wird. Für die Dauer jeder Wartezeit siehe [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Apple, [Zusätzliche Xcode-Komponenten herunterladen und installieren](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Komponenten-Einstellungen, die Zahl rückgewinnbaren Speichers und das Löschen einer Runtime.
- Apple, [Simulierte und physische Geräte im Device Hub verwalten](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Simulatoren hinzufügen und entfernen.
- `xcrun simctl help delete`, `xcrun simctl runtime help` und `xcrun simctl help create`, ausgeführt mit Xcode 27.3 auf macOS. Die oben zitierten Optionen für Löschen und Runtime.
