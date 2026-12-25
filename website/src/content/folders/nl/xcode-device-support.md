---
title: "Kan ik Xcode iOS DeviceSupport verwijderen? Wat het bevat en wat terugkomt"
description: Ja. De DeviceSupport-mappen zijn kopieën van symbolen van apparaten die je aansloot. Xcode kopieert ze opnieuw, langzaam, de volgende keer dat die OS-versie aansluit.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Ja. Het bevat symboolbestanden voor apparaten die je aansloot, niet je projecten of je archieven.
comesBack: Ja, opnieuw gekopieerd van het apparaat de volgende keer dat er een met die OS-versie aansluit. De eerste aansluiting daarna is trager.
lightmac: Opschonen met één klik bewaart de nieuwste OS-versie per platform en neemt oudere mee na 60 dagen ongebruikt.
---

Ja, je kunt `~/Library/Developer/Xcode/iOS DeviceSupport` verwijderen. Het is een cache van debugsymbolen voor de besturingssystemen van apparaten die je hebt aangesloten op Xcode. Niets van jou staat erin. Als je een apparaat met die OS-versie opnieuw aansluit, worden de symbolen opnieuw gekopieerd, en die eerste aansluiting is traag.

Apple documenteert deze map niet, dus deze pagina zegt alleen waar de map voor is en wat LightMac observeerde. Het belooft geen internals.

## Wat staat er in iOS DeviceSupport?

Eén map per OS-versie van een apparaat dat je aansloot, plus zusters voor de andere platforms. Elk bevat symbolen voor dat OS, die Xcode gebruikt als je een app op het apparaat debugt. Je app roept systeemcode aan die niet in je project staat, en die symbolen beschrijven haar.

| Map | Platform |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone en iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | Andere Macs waarop je debugt |

Je zult niet alle vier op elke Mac zien. Een map bestaat alleen voor een platform waarvoor je een apparaat aansloot. Op een van onze Macs bestond geen van hen überhaupt, omdat geen fysiek apparaat was aangesloten.

## Is het veilig om DeviceSupport te verwijderen?

Ja. Deze bestanden zijn kopieën, en het apparaat is het origineel. Als een OS-versie oud is en je geen apparaat hebt dat haar draait, heb je de map misschien nooit meer nodig. Als je haar wel nodig hebt, haalt Xcode haar opnieuw. De gebruikelijke kosten zijn een wachttijd terwijl Xcode het apparaat voorbereidt voor debuggen.

Stop Xcode voordat je de map met de hand leegt. Dat voorkomt dat Xcode schrijft in een map die je verwijdert.

## Hoeveel ruimte kan ik terugkrijgen?

Het bevat een map voor elke OS-versie die je aansloot, dus een telefoon bijgewerkt door meerdere releases kan er meerdere achterlaten. Controleer hoe groot die van jou is voordat je beslist:

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

Dat commando leest alleen. De mappen voor versies waarvoor je geen apparaat meer hebt, zijn degene die het waard zijn te verwijderen. De nieuwste versie is degene die je bij je volgende aansluiting het meest waarschijnlijk nodig hebt.

## Wat LightMac doet met DeviceSupport

LightMac bewaart de nieuwste OS-versie in elke platformmap en laat hem met rust. Oudere versies gaan in Opschonen met één klik zodra ze gedurende 60 dagen ongebruikt hebben gestaan. Hun symboolcaches gaan na 3 dagen. Alles wat wordt verwijderd, gaat naar de prullenbak, en Ongedaan maken zet het terug.

Die regel bewaart de map die je waarschijnlijk zult gebruiken en leegt degene waar je voorbij bent. De lijst van wat Opschonen mag meenemen, staat op [Wat LightMac opschoont](/nl/safety/).

## Is DeviceSupport hetzelfde als simulators of archieven?

Nee. DeviceSupport is voor fysieke apparaten. [Simulators](/nl/folders/xcode-simulators/) zijn een aparte map, en een simulatorapparaat bevat apps en gegevens die niet terugkomen. [Archieven](/nl/folders/xcode-archives/) zijn builds die je verzond, en Apple zegt ze te bewaren. Van de drie is DeviceSupport degene die vanzelf terugkomt.

Hoe lang elke ontwikkelmap nodig heeft om terug te komen, staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Apple, [Je app bouwen om debuginformatie op te nemen](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Wat debugsymbolen zijn en waarom debuggen ze nodig heeft.
- Apple, [Je gesimuleerde en fysieke apparaten beheren in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Fysieke apparaten koppelen aan Xcode.
- Apple publiceert geen pagina voor de DeviceSupport-mappen zelf. De mapnamen en de zusters per platform komen uit het controleren van onze eigen Macs en de regels van LightMac.
