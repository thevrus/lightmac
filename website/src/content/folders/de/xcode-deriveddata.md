---
title: "Kann ich Xcode DerivedData löschen? Was es hält und was es kostet"
description: Ja. ~/Library/Developer/Xcode/DerivedData ist Build-Ausgabe. Sie zu löschen kostet einen vollständigen Build und einen neuen Index pro Projekt, und nichts von Ihnen ist darin.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Ja. Es hält Build-Ausgabe, Indizes und Protokolle. Ihr Quellcode, Ihre Git-Historie und Ihre Archive sind nicht darin.
comesBack: Alles außer alten Build- und Test-Protokollen. Der nächste Build jedes Projekts ist ein vollständiger Build, und die Indizierung beginnt von vorn.
lightmac: „Bereinigen“ in der App nimmt DerivedData, bei geschlossenem Xcode auch kürzlich verwendete Ordner. Der Ordner eines gelöschten Projekts geht sofort.
measured: 1,6 MB im Standardordner und 1,4 GB derselben Art Ausgabe in einem Swift-Paket (Dezember 2026)
---

Ja, Sie können Xcode DerivedData löschen. `~/Library/Developer/Xcode/DerivedData` ist der Ort, an dem Xcode ablegt, was es baut: kompilierte Produkte, der Code-Index, Build-Protokolle und Swift-Paket-Checkouts. Nichts davon ist Quellcode. Löschen Sie es, beginnt der nächste Build jedes Projekts von vorn. Das ist der ganze Preis.

## Was ist in DerivedData?

Ein Ordner pro Projekt, nach dem Projekt plus einem Hash benannt, zum Beispiel `MyApp-abcdefghijklmnop`. In jedem davon:

| Ordner | Was er hält |
| --- | --- |
| `Build` | Kompilierte Apps, Frameworks und Zwischendateien (.o) |
| `Index.noindex` | Der Index hinter Code-Vervollständigung, „Springe zur Definition“ und Suche |
| `Logs` | Build-, Test- und Lauf-Protokolle, die im Report-Navigator von Xcode |
| `SourcePackages` | Ausgecheckte Swift-Pakete und heruntergeladene Binär-Artefakte |

Neben den Projektordnern sitzen gemeinsame Caches wie `ModuleCache.noindex` und `CompilationCache.noindex`. Alle Projekte nutzen diese, und der nächste Build füllt sie erneut.

## Ist es sicher, DerivedData zu löschen?

Ja. Abgesehen von alten Build- und Test-Protokollen geht dort nichts verloren: Ein Build schreibt alles erneut. Beenden Sie Xcode zuerst, wenn Sie es im Finder leeren. Sonst kann Xcode in den eben entfernten Ordner schreiben.

Xcode 27 hat einen Menüpunkt „Derived Data“ löschen hinzugefügt, der den Ordner für das geöffnete Projekt leert. Im [WWDC26-Xcode-Labor](https://developer.apple.com/videos/play/wwdc2026/8013/) gab das Xcode-Team zwei gute Gründe, ihn zu nutzen: Ihnen fehlt Festplattenplatz oder ein Build hängt. Sie sagten auch, es zu leeren, um einen Fehler zu beheben, sei meist ein Workaround für einen Bug, und ein Fehler, der immer wiederkommt, verdiene einen Bug-Bericht.

## Wie lösche ich DerivedData?

Drei Wege, vom engsten zum weitesten:

1. Nutzen Sie in Xcode 27 „Derived Data löschen“ für das offene Projekt.
2. Um den Ordner zu sehen, gehen Sie zu Xcode > Einstellungen > Orte und klicken Sie auf den Pfeil neben dem Derived-Data-Pfad.
3. Um alles zu leeren, beenden Sie Xcode und führen Sie aus:

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

Dieser Befehl überspringt den Papierkorb. Den Ordner im Finder in den Papierkorb zu ziehen tut dieselbe Aufgabe und kann rückgängig gemacht werden.

## Warum ist mein DerivedData-Ordner fast leer?

Auf einem unserer Macs hielt der Standardordner 1,6 MB, was gerade zwei gemeinsame Caches waren. Die Build-Ausgabe war andernorts. Ein in Terminal gebautes Swift-Paket legte 1,4 GB in seinen eigenen Ordner `.build/out`, ausgelegt wie DerivedData mit `Intermediates.noindex`, `Products` und `ModuleCache.noindex`. `swift build --help` nennt den Grund: Die Standard-Build-Engine heißt jetzt Swift Build, dieselbe Engine, die Xcode nutzt, und sie schreibt in den Ordner `.build` des Pakets. Ein Build-Skript, das `xcodebuild -derivedDataPath <folder>` übergibt, tut absichtlich dasselbe.

`~/Library/Developer/Xcode/DerivedData` zu leeren berührt keinen dieser Ordner. Bevor Sie entscheiden, Ihr Build-Cache sei klein, schauen Sie in Ihren Projekten nach `.build`-Ordnern und nach Ordnern namens `DerivedData`.

## Macht das Löschen von DerivedData Xcode schneller?

Für sich allein nicht. Der erste Build danach ist langsamer, weil nichts zwischengespeichert ist. Builds danach laufen mit üblicher Geschwindigkeit. Was das Leeren beheben kann, ist ein defekter Zustand: veraltete Index-Ergebnisse, ein Build, der erst nach sauberem Start gelingt, oder Vorschauen, die sich weigern zu aktualisieren. Ist das nicht Ihr Problem, ist der einzige Gewinn Festplattenplatz.

## Was LightMac mit DerivedData tut

LightMac liest, zu welchem Projekt jeder DerivedData-Ordner gehört. Ist das Projekt von der Festplatte fort, wird dieser Ordner niemals neu aufgebaut, also geht er sofort in die Bereinigung mit einem Klick. Existiert das Projekt noch, lässt „Bereinigen“ in der App einen kürzlich verwendeten Ordner in Ruhe, solange Xcode geöffnet ist. Ist Xcode geschlossen, kann es den Ordner eines aktuellen Projekts nehmen, und der nächste Build ist ein vollständiger. Der Befehl `clm` wartet, bis der Ordner 3 Tage ungenutzt war. Alles, was LightMac entfernt, geht in den Papierkorb, und Rückgängig legt es zurück. Die vollständige Liste dessen, was es bereinigen darf, steht in [Was LightMac bereinigt](/de/safety/).

Die anderen großen Xcode-Ordner arbeiten anders. [Simulatoren](/de/folders/xcode-simulators/) halten Apps und Daten, die Sie darauf gelegt haben. [Geräteunterstützung](/de/folders/xcode-device-support/) kommt nur zurück, wenn Sie dieses Gerät erneut anstecken, und [Archive](/de/folders/xcode-archives/) kommen nie zurück. Wie lange Sie nach dem Löschen jedes Entwicklerordners warten, steht in [Entwicklerdateien auf einem Mac: was Sie löschen können und was zurückkommt](/de/articles/what-developer-files-on-a-mac-come-back/).

## Quellen

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26-Sitzung 8013. Der Menüpunkt „Derived Data löschen“ und wann das Xcode-Team denkt, Sie sollten ihn nutzen.
- Apple, `xcodebuild(1)`-Manpage (`man xcodebuild` im Terminal). `-derivedDataPath` setzt den Ordner für Derived Data.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), die Build-Engine hinter Xcode und, standardmäßig, `swift build`. Bestätigt mit `swift build --help` auf Swift 6.4.
