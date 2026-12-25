---
title: "Kan ik Xcode DerivedData verwijderen? Wat het bevat en wat het kost"
description: Ja. ~/Library/Developer/Xcode/DerivedData is builduitvoer. Het verwijderen ervan kost één volledige build en een nieuwe index per project, en niets van jou staat erin.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Ja. Het bevat builduitvoer, indexen en logboeken. Je broncode, git-historie en archieven staan er niet in.
comesBack: Alles behalve oude build- en testlogboeken. De volgende build van elk project is een volledige build, en indexeren begint opnieuw.
lightmac: Opschonen in de app neemt DerivedData mee, ook recente mappen als Xcode dicht is. De map van een verwijderd project gaat direct.
measured: 1.6 MB in de standaardmap, en 1.4 GB van dezelfde soort uitvoer in één Swift-pakket (december 2026)
---

Ja, je kunt Xcode DerivedData verwijderen. `~/Library/Developer/Xcode/DerivedData` is waar Xcode plaatst wat het bouwt: gecompileerde producten, de code-index, buildlogboeken en Swift-pakketcheckouts. Niets ervan is broncode. Verwijder het en de volgende build van elk project begint helemaal opnieuw. Dat zijn de hele kosten.

## Wat staat er in DerivedData?

Eén map per project, benoemd naar het project plus een hash, zoals `MyApp-abcdefghijklmnop`. In elk ervan:

| Map | Wat het bevat |
| --- | --- |
| `Build` | Gecompileerde apps, frameworks en intermediaire objectbestanden |
| `Index.noindex` | De index achter codeaanvulling, ga-naar-definitie en zoeken |
| `Logs` | Build-, test- en runlogboeken, degene in de Rapportsnavigator van Xcode |
| `SourcePackages` | Uitgecheckte Swift-pakketten en gedownloade binaire artefacten |

Naast de projectmappen staan gedeelde caches, zoals `ModuleCache.noindex` en `CompilationCache.noindex`. Alle projecten gebruiken deze, en de volgende build vult ze opnieuw.

## Is het veilig om DerivedData te verwijderen?

Ja. Behalve oude build- en testlogboeken gaat er niets verloren: een build schrijft het allemaal opnieuw. Stop Xcode eerst als je hem in Finder leegt. Anders kan Xcode schrijven in de map die je zojuist verwijderde.

Xcode 27 voegde een menu-item Verwijder Derived Data toe, dat de map leegt voor het project dat je open hebt staan. In het [WWDC26 Xcode-lab](https://developer.apple.com/videos/play/wwdc2026/8013/) gaf het Xcode-team twee goede redenen om het te gebruiken: je hebt geen schijfruimte meer, of een build is vastgelopen. Ze zeiden ook dat het legen ervan om een storing te verhelpen meestal het omzeilen van een bug is, en dat een storing die blijft terugkomen een bugrapport verdient.

## Hoe verwijder ik DerivedData?

Drie manieren, van de smalste tot de breedste:

1. Gebruik in Xcode 27 Verwijder Derived Data voor het geopende project.
2. Om de map te zien, ga je naar Xcode > Instellingen > Locaties en klik je op de pijl naast het Derived Data-pad.
3. Om alles te legen, stop je Xcode en voer je uit:

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

Dat commando slaat de prullenbak over. De map naar de prullenbak slepen in Finder doet dezelfde taak en kan ongedaan worden gemaakt.

## Waarom is mijn DerivedData-map bijna leeg?

Op een van onze Macs bevatte de standaardmap 1.6 MB, wat slechts twee gedeelde caches waren. De builduitvoer stond elders. Een Swift-pakket gebouwd in Terminal plaatste 1.4 GB in zijn eigen map `.build/out`, ingedeeld zoals DerivedData met `Intermediates.noindex`, `Products` en `ModuleCache.noindex`. `swift build --help` noemt de reden: de standaard-buildengine is nu Swift Build, dezelfde engine die Xcode gebruikt, en hij schrijft in de map `.build` van het pakket. Een buildscript dat `xcodebuild -derivedDataPath <folder>` doorgeeft, doet bewust hetzelfde.

Het legen van `~/Library/Developer/Xcode/DerivedData` raakt geen van die mappen aan. Voordat je beslist dat je buildcache klein is, kijk in je projecten naar `.build`-mappen en naar mappen genaamd `DerivedData`.

## Maakt het verwijderen van DerivedData Xcode sneller?

Niet op zichzelf. De eerste build daarna is trager, omdat er niets in de cache staat. Builds daarna draaien op de gebruikelijke snelheid. Wat het legen ervan kan verhelpen, is een kapotte staat: verouderde indexresultaten, een build die faalt totdat hij schoon begint, of previews die weigeren bij te werken. Als dat niet jouw probleem is, is de enige winst schijfruimte.

## Wat LightMac doet met DerivedData

LightMac leest bij welk project elke DerivedData-map hoort. Als het project van schijf weg is, zal niets die map ooit opnieuw opbouwen, dus hij gaat direct in de opschoning met één klik mee. Als het project nog bestaat, laat Opschonen in de app een recent gebruikte map met rust zolang Xcode open is. Is Xcode dicht, dan kan het de map van een recent project meenemen, en de volgende build is een volledige. Het commando `clm` wacht tot de map 3 dagen ongebruikt is. Alles wat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. De volledige lijst van wat het mag opschonen, staat op [Wat LightMac opschoont](/nl/safety/).

De andere grote Xcode-mappen werken anders. [Simulators](/nl/folders/xcode-simulators/) bevatten apps en gegevens die je erop zette. [Apparaatondersteuning](/nl/folders/xcode-device-support/) komt alleen terug als je dat apparaat opnieuw aansluit, en [archieven](/nl/folders/xcode-archives/) komen nooit terug. Hoe lang je wacht na het verwijderen van elke ontwikkelmap, staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), WWDC26-sessie 8013. Het menu Verwijder Derived Data, en wanneer het Xcode-team denkt dat je het moet gebruiken.
- Apple, `xcodebuild(1)`-manpagina (`man xcodebuild` in Terminal). `-derivedDataPath` stelt de map in voor derived data.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), de buildengine achter Xcode en, standaard, `swift build`. Bevestigd met `swift build --help` op Swift 6.4.
