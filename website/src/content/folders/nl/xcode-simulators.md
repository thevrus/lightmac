---
title: "Kan ik Xcode-simulators verwijderen? Apparaten versus runtimes, veilig"
description: Ja, maar twee verschillende dingen schuilen onder één naam. Apparaten bevatten je testapps en gegevens. Runtimes zijn de grote OS-images, en Xcode kan ze opnieuw downloaden.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: Meestal. Een runtime is een download die je opnieuw kunt halen. Een apparaat bevat apps en gegevens die je erop zette, en die komen niet terug.
comesBack: Een runtime downloadt opnieuw uit Xcode. Een verwijderd apparaat kan opnieuw worden gemaakt, leeg. Zijn apps en gegevens zijn weg.
lightmac: Opschonen met één klik neemt alleen een simulator mee waarvan de runtime werd verwijderd, aangezien hij niet meer kan starten. Elke andere simulator wacht op jou.
measured: 23 GB in CoreSimulator/Devices over 6 simulators op 2 runtimes (iOS 26.5 en iOS 27.0); de grootste simulator is 6.07 GB en de kleinste 2.35 GB, op Xcode 27.3 (december 2026)
---

Ja, je kunt simulators verwijderen, maar "simulator" betekent twee dingen, en ze gedragen zich anders. Een runtime is de besturingssysteemimage, en Xcode downloadt hem opnieuw telkens als je erom vraagt. Een apparaat is één gesimuleerde telefoon met zijn eigen apps en gegevens. Een apparaat verwijderen staat dichter bij een telefoon wissen dan bij een cache legen.

## Wat is het verschil tussen een simulatorapparaat en een runtime?

Een runtime is het systeem zelf (iOS, of watchOS, tvOS, visionOS). Een apparaat is een model, zoals een iPhone, ingesteld om op één runtime te draaien.

| | Apparaat | Runtime |
| --- | --- | --- |
| Wat het is | Eén gesimuleerde telefoon, met zijn apps, instellingen en bestanden | De OS-image waarop het apparaat opstart |
| Waar | `~/Library/Developer/CoreSimulator/Devices`, één map per apparaat | Beheerd door Xcode, niet in die map |
| Verloren bij verwijdering | Je testapps en hun gegevens | Niets in de runtime. Apparaten erop gebouwd stoppen met opstarten totdat je haar opnieuw installeert, en Opschonen van LightMac neemt ze dan mee |
| Verwijder met | Device Hub, of `simctl delete` | Xcode > Instellingen > Componenten, of `simctl runtime delete` |

Op een van onze Macs was de Devices-map 23 GB over 6 simulators op 2 runtimes. De grootste simulator was 6.07 GB en de kleinste 2.35 GB. `xcrun simctl runtime list` toonde de twee runtimes als aparte schijfimages, dus die 23 GB bevatte ze niet.

## Hoe verwijder ik ongebruikte runtimes?

Kies in Xcode Xcode > Instellingen en klik op Componenten. [De documentatie van Apple](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) zegt dat Xcode elk geïnstalleerd component toont met de opslag die je kunt herstellen. Klik onder Andere geïnstalleerde platforms op de informatknop naast een runtime en klik op Verwijderen. Om er een terug te krijgen, gebruik je de knop Haal, of Voeg platforms toe voor een oudere release.

Vermeld vanuit Terminal eerst. Vermelden leest alleen:

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` toont de verwijderopties: een specifieke runtime, `--notUsedSinceDays <days>`, `--unusable`, of `--outdated`. Het heeft ook `--dry-run`, dat afdrukt wat zou worden verwijderd en niets verwijdert. Voer dat eerst uit.

## Wat doet simctl delete unavailable?

Het verwijdert simulatorapparaten die de huidige Xcode niet kan draaien. `xcrun simctl help delete` beschrijft het als het verwijderen van "devices that are not supported by the current Xcode SDK". Nadat je een runtime verwijdert, blijven de apparaten die erop waren gebouwd achter zonder manier om op te starten, en dit commando wist ze.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

Het eerste commando toont welke apparaten als niet-beschikbaar zijn gemarkeerd. Dezelfde helptekst vermeldt twee andere vormen. `unused-default` verwijdert standaardapparaten die nooit werden gebruikt, en `all` verwijdert elk apparaat. Een apparaat dat op deze manier wordt verwijderd, is weg. Zijn apps en gegevens komen niet terug.

## Is het veilig om een simulatorapparaat te verwijderen?

Het is veilig voor je Mac en voor je broncode. Niets in een apparaat is broncode. Wat je verliest, is wat je erop instelde: een ingelogd testaccount, een database gevuld met de hand, een geseedde app-staat. Als je dat opnieuw opbouwt uit een script, kost verwijderen niets. Als je dat niet doet, bewaar het apparaat.

Je kunt er altijd een nieuw van maken. Device Hub, dat Apple documenteert onder [Je gesimuleerde en fysieke apparaten beheren](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub), maakt een simulator voor elke geïnstalleerde runtime, of `xcrun simctl create <name> <device type> [<runtime>]` doet hetzelfde. Het nieuwe apparaat begint leeg.

Sleep de CoreSimulator-map niet met de hand naar de prullenbak. Xcode en `simctl` bewaren een lijst van apparaten, en een map verwijderd achter hun rug laat entries achter die naar niets wijzen.

## Wat LightMac doet met simulators

LightMac behandelt een simulatorapparaat als koud, en zijn Opschonen met één klik neemt er een alleen mee als zijn runtime is verwijderd, zodat hij niet meer kan starten. Elk ander apparaat wacht tot jij kiest, omdat het apps en gegevens kan bevatten die je wilt. Een apparaat dat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug.

Kleinere simulatorbestanden zijn gewone cache. De map `data/tmp` van elk apparaat en `~/Library/Logs/CoreSimulator` zijn junk. `CoreSimulator/Caches`, de playground-simulators in `~/Library/Developer/XCPGDevices` en de SwiftUI-preview-simulators in `~/Library/Developer/Xcode/UserData/Previews` zijn caches die Opschonen in de app meeneemt, ook recent gebruikte. Het commando `clm` wacht tot ze 3 dagen ongebruikt zijn. Een simulator van die runtime bouwt zijn cache opnieuw op de volgende keer dat hij opstart. De volledige lijst staat op [Wat LightMac opschoont](/nl/safety/).

De naburige Xcode-mappen volgen verschillende regels. [DerivedData](/nl/folders/xcode-deriveddata/) is builduitvoer die terugkomt bij de volgende build, en [apparaatondersteuning](/nl/folders/xcode-device-support/) komt terug als een apparaat met die OS-versie aansluit. Voor hoe lang elke wachttijd is, zie [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Apple, [Aanvullende Xcode-componenten downloaden en installeren](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Componenteninstellingen, het cijfer voor herstelbare opslag, en een runtime verwijderen.
- Apple, [Je gesimuleerde en fysieke apparaten beheren in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Simulators toevoegen en verwijderen.
- `xcrun simctl help delete`, `xcrun simctl runtime help` en `xcrun simctl help create`, uitgevoerd met Xcode 27.3 op macOS. De hierboven geciteerde verwijder- en runtime-opties.
