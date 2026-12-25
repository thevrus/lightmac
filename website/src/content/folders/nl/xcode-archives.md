---
title: "Kan ik Xcode-archieven verwijderen? Waarom Apple zegt verzonden builds te bewaren"
description: Alleen als de build niet in de App Store of TestFlight staat. Apple zegt het archief van elke build die je distribueert te bewaren, omdat crashrapporten zijn dSYM nodig hebben.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Alleen voor builds die je nooit verzond. Apple zegt het archief van elke build die je distribueert te bewaren.
comesBack: Nee. Een archief is een build die je één keer maakte. Dezelfde bron later opnieuw bouwen geeft niet dezelfde dSYM.
lightmac: Alleen review, nooit met één klik. LightMac vermeldt archieven, en ook .xcarchive-bestanden in projecten, voor jou om te beslissen.
---

Alleen als je die build nooit verzond. `~/Library/Developer/Xcode/Archives` bevat de archieven die je maakte met Product > Archief, en de instructie van Apple in de Xcode-documentatie is bot: "You must retain the Xcode archive for each build of your app you distribute." Anders dan de meeste ontwikkelmappen maakt niets een archief opnieuw.

## Wat staat er in een Xcode-archief?

Een archief is een build van je app met zijn debuggegevens, bewaard als een `.xcarchive`-bundel. Apple's [Een archief van je app maken](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app) zegt dat als je distribueert, Xcode de inhoud van het archief opnieuw verpakt voor de methode die je kiest. Als je archiveert, [verzamelt Xcode alle binaries en `dSYM`-bestanden](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) voor je app en bewaart ze erin.

Je ziet ze in de Archieven-organizer: Venster > Organizer, kies je app, en klik op Archieven onder Producten. De bestanden staan onder het pad hierboven, dus Finder toont ze ook.

## Waarom zegt Apple archieven te bewaren?

Voor crashrapporten. Een binary en zijn `dSYM`-bestand zijn aan elkaar verbonden door een build-UUID, en de twee zijn alleen compatibel als de UUID's identiek zijn. Dezelfde bron opnieuw bouwen met een andere Xcode-versie of buildinstellingen, en de UUID's komen niet overeen. De pagina van Apple zegt de "`dSYM`-bestanden voor de specifieke builds die je distribueert" te bewaren.

Zonder de overeenkomende dSYM is een crashrapport een lijst van hexadecimale adressen. Xcode voegt symboolnamen toe aan crashrapporten als de juiste dSYM-bestanden op de Mac staan. Apple zegt ook dat zonder het archief "you might not be able to diagnose an issue from crash reports."

## Welke archieven zijn veilig te verwijderen?

| Archief | Veilig te verwijderen? |
| --- | --- |
| Een build die je nooit uploadde of exporteerde | Meestal ja |
| Een build in TestFlight of in de App Store | Bewaar, tenzij je zijn dSYM's elders bewaarde |
| De nieuwste build van elke verzonden versie | Bewaar |
| Een build van een versie die niemand meer kan draaien | Jouw keuze |

Als je symbolen met een build uploadde, kan App Store Connect symboolnamen toevoegen aan de crashrapporten die het aanlevert aan de Crashes-organizer. Je kunt ook een archief selecteren in de Archieven-organizer en debugsymbolen erin downloaden, volgens [de Xcode-help van Apple](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), wat helpt als het archief dat je nog hebt ze mist.

Controleer een dSYM tegen een binary voordat je het archief weggooit:

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

Overeenkomende UUID's betekenen dat het paar bij elkaar hoort.

## Maakt het verwijderen van een archief veel ruimte vrij?

Dat hangt af van de app. Elk archief draagt een volledige build en zijn symbolen, dus de map groeit met elke versie die je verzendt. Controleer hem voordat je beslist, aangezien het commando alleen leest:

```
du -sh ~/Library/Developer/Xcode/Archives
```

We hadden geen Archives-map op de Mac die we maten, dus deze pagina geeft geen grootte.

## Wat LightMac doet met archieven

LightMac neemt een archief nooit met één klik mee. Archieven staan in de review-laag: vermeld zodat je ze kunt zien, en alleen verwijderd als je kiest. Dat dekt `~/Library/Developer/Xcode/Archives` en elk `.xcarchive` in een project. Alles wat je verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug, maar een archief dat je uit de prullenbak leegde, komt niet terug. Wat Opschonen mag meenemen, staat vermeld op [Wat LightMac opschoont](/nl/safety/).

Andere Xcode-mappen zijn veiliger te legen. [DerivedData](/nl/folders/xcode-deriveddata/) wordt opnieuw opgebouwd door de volgende compilatie, en [apparaatondersteuning](/nl/folders/xcode-device-support/) wordt opnieuw gekopieerd als een apparaat aansluit. Hoe lang elke wachttijd is: [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Apple, [Je app bouwen om debuginformatie op te nemen](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Build-UUID's, dSYM-bestanden bewaren, en de instructie om elk gedistribueerd archief te bewaren.
- Apple, [Een archief van je app maken](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). Wat een archief is en de Archieven-organizer.
- Apple, [Problemen diagnosticeren met crashrapporten en apparaatlogboeken](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Het archief bewaren voordat je distribueert.
- Apple, [Debugsymbolen downloaden](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode voegt dSYM-bestanden in in het geselecteerde archief.
