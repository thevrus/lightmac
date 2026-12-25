---
title: Waarom Mac-opslag vol blijft nadat je bestanden verwijdert
description: De prullenbak, purgeerbare ruimte en een sparse schijfimage veranderen elk wat "vrij" betekent. Hier staat welk Mac-opslaggetal je vandaag echt kunt vrijmaken.
date: 2026-12-10
updated: 2026-12-11
---

Opslag kan drie verschillende dingen "gebruikt" noemen. Slechts één is ruimte die je vandaag kunt vrijmaken. De prullenbak behoudt zijn bestanden nog steeds. Purgeerbare ruimte wordt geteld als beschikbaar en als gebruikt. Een sparse schijfimage kan zo groot lijken als zijn limiet terwijl hij veel minder gebruikt. Lees ze apart.

## Waarom maakte het verwijderen van bestanden geen ruimte vrij?

Een bestand naar de prullenbak verplaatsen maakt de schijf niet vrij. [Apple zegt dat de ruimte terugkomt als je de prullenbak leegt.](https://support.apple.com/en-us/102624) Tot die tijd heeft Opslag gelijk die bestanden te blijven tellen, en een opschoning die bij de prullenbak stopte, heeft het werk dat het getal op het scherm impliceert, niet afgemaakt.

Kijk in de prullenbak voordat je hem leegt. Het punt van dat wachten is dat je een bestand kunt terugzetten. LightMac zet wat het verwijdert daarheen, dus "vrijgemaakt" in de app is ruimte die terugkomt als de prullenbak wordt geleegd, niet als de opschoning klaar is. Na 7 dagen verwijdert LightMac wat Opschonen heeft verplaatst, tenzij je dat uitzet in Instellingen.

## Waarom zegt een installer dat de schijf vol is terwijl Finder ruimte toont?

[Apple splitst twee woorden die mensen als één behandelen.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) Vrije ruimte is fysiek open. Beschikbare ruimte is vrije ruimte plus purgeerbare caches. Dezelfde bytes kunnen tegelijk beschikbaar en gebruikt zijn.

Daarom kan Finder ruimhartig lijken terwijl een installer zegt dat de schijf vol is. De installer vroeg om fysiek vrije ruimte. Opslag antwoordde met beschikbare ruimte, purgeerbaar inbegrepen. Geen van beide getallen is een glitch. Ze zijn antwoorden op verschillende vragen.

Je wist "purgeerbaar" niet als map. macOS laat het vallen als een download, een kopie of een installatie de ruimte nodig heeft. Het najagen met een opschoner, alsof het een hoop junk met een pad was, is hoe mensen eindigen met iets te verwijderen dat nooit een cache was. Wat je niet moet aanraken terwijl je echte ruimte maakt, staat in [Wat een Mac-opschoner nooit mag verwijderen](/nl/articles/what-a-mac-cleaner-must-never-delete/).

## Hoe verwijder ik lokale Time Machine-snapshots?

Time Machine bewaart lokale snapshots op de Mac, zodat je een bestand kunt herstellen als de back-upschijf is losgekoppeld. [De pagina van Apple](https://support.apple.com/en-us/102154), bijgewerkt op 6 juli 2026, zegt dat de opstartschijf ongeveer elk uur een snapshot krijgt, bewaard gedurende 24 uur, plus een snapshot van de laatste geslaagde back-up totdat ruimte nodig is, plus een genomen vóór een macOS-update.

Dezelfde pagina zegt dat je Mac snapshotruimte telt als beschikbare opslag. Snapshots horen een download, een kopie of een installatie niet te blokkeren. Time Machine verwijdert ze als ze verouderen, en als iets anders de ruimte nodig heeft. Op een schijf met volop vrije ruimte mogen ze blijven staan.

Als je ze nu weg wilt hebben, gebruiken de eigen stappen van Apple geen Terminal. Open de Time Machine-instellingen (Systeeminstellingen, Algemeen, Time Machine op macOS Ventura en later). Klik op Opties, kies Handmatig bij Back-upfrequentie, en klik op Gereed. Wacht een paar minuten. Zet het schema weer aan. Time Machine onthoudt de back-upschijven nog steeds.

Je kunt eerst kijken. Kies in Schijfhulpprogramma Weergave, daarna Toon APFS-snapshots, en selecteer het opstartvolume. De tabel heeft een kolom Soort. Een Time Machine-snapshot en een systeem-snapshot zijn niet dezelfde rij. Dit artikel geeft geen commando dat elke snapshot op de schijf verwijdert. Ze vermelden is genoeg om te zien of er welke bestaan:

```
tmutil listlocalsnapshots /
```

Dat commando leest alleen.

## Waarom is Docker.raw zo groot?

Docker Desktop bewaart Linux-containers en -images in één schijfimage op de Mac. [De Mac-FAQ van Docker](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) zegt dat andere tools misschien de maximale grootte van dat bestand tonen, niet de ruimte die het gebruikt. Instellingen, Bronnen, Geavanceerd toont beide cijfers: het plafond, en wat de image echt verbruikt.

Finder is vaak de tool die het plafond toont. Een bestand dat daar enorm lijkt, kan een fractie daarvan gebruiken. Het in Finder verwijderen gooit de Linux-machine weg: images, containers en volumes. De maximale grootte verlagen doet hetzelfde. Docker zegt dat de huidige image wordt verwijderd, en alles erin gaat mee.

Om te zien wat er echt terug te winnen is, vraag je het aan Docker, vanuit een gewoon Terminal-venster:

```
docker system df
```

`docker system prune` verwijdert gestopte containers, ongebruikte netwerken, dangling images en buildcache. Het vraagt eerst. Het verwijdert geen volumes, tenzij je een vlag toevoegt die dit artikel niet zal toevoegen, omdat volumes databases en andere gegevens bevatten die je wilde bewaren. Docker stoppen als je ermee klaar bent, is de snelheidsvraag, behandeld in [Waarom is mijn Mac traag?](/nl/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Op welk getal moet je handelen

| Waar je naar kijkt | Wat het bevat | Wat je vandaag kunt doen |
| --- | --- | --- |
| Opslag, na een opschoning die de prullenbak gebruikte | Bestanden die nog in de prullenbak staan | Open de prullenbak, controleer hem, leeg hem |
| Beschikbare ruimte, groter dan vrije ruimte | Vrije ruimte plus purgeerbare caches en lokale snapshots | Laat macOS die ruimte opgeven als iets het nodig heeft |
| Eén enorm bestand in Finder, een Docker-schijfimage | De maximale grootte van de image, die ver boven de gebruikte bytes kan liggen | Lees de echte grootte in de instellingen van Docker. Snoei binnen Docker |

Als de opstartschijf echt vol is, en de Mac traag is vanwege die, is dat een ander probleem dan een getal dat er alleen vol uitziet. De controles voor een trage Mac staan in het artikel hierboven gelinkt.

## Bronnen

- Apple, [Opslagruimte vrijmaken op de Mac](https://support.apple.com/en-us/102624). Bijgewerkt op 16 oktober 2026. De prullenbak behoudt de bytes totdat je hem leegt.
- Apple, [Bestanden vinden en verwijderen op je Mac](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Vrije ruimte en beschikbare ruimte.
- Apple, [Over lokale Time Machine-snapshots](https://support.apple.com/en-us/102154). Bijgewerkt op 6 juli 2026. Hoe lang snapshots duren, en hoe Apple zegt ze te verwijderen.
- Apple, [APFS-snapshots bekijken in Schijfhulpprogramma](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Docker Docs, [Veelgestelde vragen voor Docker Desktop voor Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Maximale grootte versus verbruikte ruimte, en wat het verlagen van de limiet verwijdert.
