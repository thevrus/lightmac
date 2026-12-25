---
title: "Kann ich Xcode iOS DeviceSupport löschen? Was es hält und was zurückkommt"
description: Ja. Die DeviceSupport-Ordner sind Kopien von Symbolen von Geräten, die Sie eingesteckt haben. Xcode kopiert sie erneut, langsam, das nächste Mal, wenn diese OS-Version verbunden wird.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Ja. Es hält Symbol-Dateien für Geräte, die Sie verbunden haben, nicht Ihre Projekte oder Ihre Archive.
comesBack: Ja, erneut vom Gerät kopiert, das nächste Mal, wenn eines mit dieser OS-Version verbunden wird. Die erste Verbindung danach ist langsamer.
lightmac: Die Bereinigung mit einem Klick behält die neueste OS-Version pro Plattform und nimmt ältere nach 60 Tagen Nichtnutzung.
---

Ja, Sie können `~/Library/Developer/Xcode/iOS DeviceSupport` löschen. Es ist ein Cache von Debug-Symbolen für die Betriebssysteme von Geräten, die Sie mit Xcode verbunden haben. Nichts von Ihnen ist darin. Verbinden Sie ein Gerät mit dieser OS-Version erneut, werden die Symbole erneut kopiert, und diese erste Verbindung ist langsam.

Apple dokumentiert diesen Ordner nicht, also sagt diese Seite nur, wofür der Ordner ist und was LightMac beobachtet hat. Sie verspricht keine Interna.

## Was ist in iOS DeviceSupport?

Ein Ordner pro OS-Version eines verbundenen Geräts plus Geschwister für die anderen Plattformen. Jeder hält Symbole für dieses OS, die Xcode nutzt, wenn Sie eine App auf dem Gerät debuggen. Ihre App ruft Systemcode auf, der nicht in Ihrem Projekt ist, und diese Symbole beschreiben ihn.

| Ordner | Plattform |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone und iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | Andere Macs, auf denen Sie debuggen |

Sie sehen nicht alle vier auf jedem Mac. Ein Ordner existiert nur für eine Plattform, von der Sie ein Gerät verbunden haben. Auf einem unserer Macs existierte keiner davon, weil kein physisches Gerät eingesteckt worden war.

## Ist es sicher, DeviceSupport zu löschen?

Ja. Diese Dateien sind Kopien, und das Gerät ist das Original. Ist eine OS-Version alt und Sie haben kein Gerät, das sie ausführt, brauchen Sie den Ordner vielleicht nie wieder. Tun Sie es doch, holt Xcode ihn erneut. Der übliche Preis ist eine Wartezeit, während Xcode das Gerät zum Debuggen vorbereitet.

Beenden Sie Xcode, bevor Sie den Ordner von Hand leeren. Das vermeidet, dass Xcode in einen Ordner schreibt, den Sie entfernen.

## Wie viel Platz kann ich zurückbekommen?

Es hält einen Ordner für jede verbundene OS-Version, also kann ein über mehrere Releases aktualisiertes Telefon mehrere hinterlassen haben. Prüfen Sie, wie groß Ihrer ist, bevor Sie entscheiden:

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

Dieser Befehl liest nur. Die Ordner für Versionen, für die Sie kein Gerät mehr haben, sind die lohnenden zum Entfernen. Die neueste Version ist die, die Sie bei Ihrer nächsten Verbindung am ehesten brauchen.

## Was LightMac mit DeviceSupport tut

LightMac behält die neueste OS-Version in jedem Plattformordner und lässt sie in Ruhe. Ältere Versionen gehen in die Bereinigung mit einem Klick, sobald sie 60 Tage ungenutzt lagen. Ihre Symbol-Caches gehen nach 3 Tagen. Alles Entfernte geht in den Papierkorb, und Rückgängig legt es zurück.

Diese Regel behält den Ordner, den Sie wahrscheinlich nutzen werden, und leert die, über die Sie hinausgewachsen sind. Die Liste dessen, was „Bereinigen“ nehmen darf, steht in [Was LightMac bereinigt](/de/safety/).

## Ist DeviceSupport dasselbe wie Simulatoren oder Archive?

Nein. DeviceSupport ist für physische Geräte. [Simulatoren](/de/folders/xcode-simulators/) sind ein separater Ordner, und ein Simulator-Gerät hält Apps und Daten, die nicht zurückkommen. [Archive](/de/folders/xcode-archives/) sind Builds, die Sie ausgeliefert haben, und Apple sagt Ihnen, sie zu behalten. Von den dreien ist DeviceSupport das, das von selbst zurückkommt.

Wie lange jeder Entwicklerordner zum Zurückkehren braucht, steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Apple, [Ihre App mit Debugging-Informationen bauen](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Was Debug-Symbole sind und warum das Debuggen sie braucht.
- Apple, [Simulierte und physische Geräte im Device Hub verwalten](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Physische Geräte mit Xcode koppeln.
- Apple veröffentlicht keine Seite zu den DeviceSupport-Ordnern selbst. Die Ordnernamen und die Geschwister pro Plattform stammen aus dem Prüfen unserer eigenen Macs und LightMacs Regeln.
