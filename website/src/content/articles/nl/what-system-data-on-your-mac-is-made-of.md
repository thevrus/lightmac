---
title: Wat Systeemgegevens op je Mac is, en hoe je het verkleint
description: Systeemgegevens is de restrij op een Mac, geen map die je kunt legen. Hier staat de kaart van wat er echt in staat, en welk deel je kunt aanraken.
date: 2026-12-10
updated: 2026-12-11
---

Systeemgegevens is de restrij, en je verkleint hem één map tegelijk. [Apple zegt dat je die categorie niet als categorie kunt beheren.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Hij bevat logboeken, caches, virtuele-geheugenbestanden, lettertypen, plug-ins en app-ondersteuning. De grootte verandert met de staat van de Mac. Je pakt de echte mappen erin aan. Een opschoner die de hele rij tegelijk aanvinkt, weet niet welk bestand hij bedoelt.

## Wat is Systeemgegevens op een Mac?

[Het opslagartikel van Apple](https://support.apple.com/en-us/102624) noemt Systeemgegevens, soms gelabeld Ander, de ruimte die wordt gebruikt door bestanden van Apple en derden die niet in Apps, Documenten, Foto's of de andere benoemde rijen passen. De categorie is een meting. Het is geen map in Finder met die naam.

Het scherm Mijn Mac van LightMac, Wat is Systeemgegevens?, meet de mappen hieronder op deze Mac. Het verwijdert niets. De opschoning met één klik neemt nog steeds alleen junk-, koude en inactieve items mee, elk met een pad.

| Wat in de rij belandde | Wie het moet aanraken | Waar het detail staat |
| --- | --- | --- |
| Caches en logboeken | Jij, nadat je weet dat de app ze opnieuw opbouwt | Hieronder, en de ontwikkelaarspagina voor buildmappen |
| De prullenbak, purgeerbare ruimte, lokale snapshots | Vooral macOS. Jij leegt de prullenbak zelf | [Waarom Mac-opslag vol blijft nadat je bestanden verwijdert](/nl/articles/why-mac-storage-numbers-disagree/) |
| Back-ups van iPhone en iPad | Jij, uit de back-uplijst van Finder, niet op mapnaam | Hieronder |
| Docker, Xcode, simulators, pakketmappen | Jij, wetende wat terugkomt | [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/) |
| Ondersteuningsbestanden van apps die je al verwijderde | Jij, gematcht op bundel-id | [Wat er achterblijft nadat je een Mac-app verwijdert](/nl/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, swap, thuismappen van andere gebruikers | Laat ze staan | Hieronder |

## Is het veilig om caches en logboeken te verwijderen?

Ja voor `~/Library/Caches` en `~/Library/Logs`. Nee voor Application Support. `~/Library/Caches` en `~/Library/Logs` zijn de gewone inhoud van deze rij. Een app hoort het verlies van een cache te overleven. De volgende start is trager terwijl hij opnieuw opbouwt. Die ruil is schijfruimte voor een wachttijd, en het maakt de Mac niet sneller. Wanneer een trage Mac en een volle schijf verschillende problemen zijn, staat in [Waarom is mijn Mac traag?](/nl/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support is gearchiveerd in dezelfde vage rij en is geen cache. Een database daarin kan de enige kopie zijn van je mail, je chats, of een bibliotheek. Die blijven staan. De lijst staat in [Wat een Mac-opschoner nooit mag verwijderen](/nl/articles/what-a-mac-cleaner-must-never-delete/).

## Snapshots, de prullenbak, en ruimte die zowel vrij als gebruikt is

Drie dingen blazen deze rij op zonder een hoop junk te zijn die je eruit kunt slepen.

Bestanden in de prullenbak tellen nog steeds totdat je hem leegt. Lokale Time Machine-snapshots worden geteld als beschikbare opslag, en Apple verwijdert ze als ze verouderen of als iets de ruimte nodig heeft. Purgeerbare ruimte kan zowel als gebruikt als beschikbaar verschijnen. Dezelfde bytes, twee antwoorden.

Niets daarvan wordt verholpen door een map genaamd Systeemgegevens te verwijderen, omdat die er geen is. De aparte getallen, en de eigen manier van Apple om lokale snapshots te laten vallen, staan in [Waarom Mac-opslag vol blijft nadat je bestanden verwijdert](/nl/articles/why-mac-storage-numbers-disagree/).

## Hoe verwijder ik oude iPhone-back-ups op een Mac?

Finder bewaart back-ups op `~/Library/Application Support/MobileSync/Backup/`. [De pagina van Apple](https://support.apple.com/en-us/108809), bijgewerkt op 20 oktober 2026, zegt je die map te openen via Ga > Ga naar map. Elke back-up is een map genaamd met een lange identifier, niet de naam van de telefoon. Daarom kies je er geen in Finder en gooi je hem weg.

Sluit het apparaat aan, selecteer het in de Finder-zijbalk, open Algemeen, en klik op Beheer back-ups. De lijst toont het apparaat en de datum. Verwijder, of archiveer als je wilt dat die back-up niet wordt vervangen. Apple zegt dat een verwijderde back-up niet kan worden hersteld. Het verwijderen ervan haalt niets van de telefoon zelf weg.

Een back-up van een telefoon die je niet meer hebt, en waarvan de gegevens op de telefoon leven die je nu gebruikt, is degene die deze rij voor niets gebruikt. De nieuwste back-up van een telefoon die je nog gebruikt, is degene die je bewaart, tenzij iCloud al een actuele kopie heeft.

## Docker, Xcode, en de apps die je verwijderde

DerivedData, apparaatsymbolen, simulator-runtimes, `node_modules` en de schijfimage van Docker zijn groot genoeg om Systeemgegevens op een ontwikkel-Mac te domineren. Ze zijn niet één soort bestand. Sommige worden opnieuw opgebouwd bij de volgende compilatie. Archieven, Docker-volumes en een project zonder lockfile niet. Die splitsing is [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

Ondersteuningsbestanden, inloghelpers en een Homebrew-record kunnen hier staan nadat de app zelf in de prullenbak zit. Match ze op bundel-id, en laat een map staan die een andere geïnstalleerde app nog gebruikt. Die controle is [Wat er achterblijft nadat je een Mac-app verwijdert](/nl/articles/what-remains-after-you-delete-a-mac-app/).

## Wat je met rust laat

`/System` is macOS. Swap en de slaapimage zijn de virtuele-geheugenbestanden die Apple in deze categorie opneemt. Ze bestaan omdat de Mac draait. Ze verwijderen is geen opschoning, en een opschoner die ze aanbiedt, mikt op het verkeerde ding.

Thuismappen van andere gebruikers zijn hun bestanden. Lettertypen die je bewust installeerde, zijn van jou. Een plug-in die een app die je nog gebruikt bij het starten laadt, is van die app, ook al archiveerde de opslagbalk hem onder Systeemgegevens.

## Waarom groeide Systeemgegevens na een macOS-update?

Mensen melden dat Systeemgegevens direct na een update springt, in threads van Apple Community zoals [700 GB na de Tahoe 26.2-upgrade](https://discussions.apple.com/thread/256239409) en [150 GB](https://discussions.apple.com/thread/256265577). Twee dingen die Apple documenteert, gebeuren op dat moment. Time Machine [neemt een lokale snapshot vóór een macOS-update](https://support.apple.com/en-us/102154), en die blijft op de schijf staan totdat Time Machine hem verwijdert. Spotlight [indexeert opnieuw na een software-update](https://support.apple.com/en-us/102321), wat op veel gegevens uren of dagen kan duren. Apple zegt niet dat een van beide een sprong van die grootte verklaart.

Geef de Mac een dag op stroom en lees de balk opnieuw. Als hij nog steeds groot is, toont `tmutil listlocalsnapshots /` of er snapshots zijn. Het leest alleen. De stappen van Apple om ze te laten vallen staan in [Waarom Mac-opslag vol blijft nadat je bestanden verwijdert](/nl/articles/why-mac-storage-numbers-disagree/).

## Waarom het getal verandert als je niets verwijderde

Apple zegt dat de categorie varieert met de huidige staat van de Mac. Een herstart laat tijdelijke bestanden vallen. [Starten in veilige modus](https://support.apple.com/en-us/102624) wist sommige systeemcaches, die opnieuw worden gemaakt terwijl je werkt. Snapshots verouderen vanzelf. De balk kan krimpen zonder dat een opschoner eraan te pas komt, en dezelfde dag weer groeien omdat een app een cache opnieuw opbouwde of Time Machine nog een snapshot nam.

Als het getal groot is, open dan de rij die past bij de tabel. Verander dat ene ding. Lees de balk opnieuw nadat hij tijd heeft gehad om opnieuw te tellen. Het opnieuw tellen is niet direct, en een tweede poging bij "Systeemgegevens" als één knop maakt het niet zo.

## Bronnen

- Apple, [Opslaginstellingen veranderen op de Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Systeemgegevens kan niet als categorie worden beheerd. Het omvat logboeken, caches, VM-bestanden, lettertypen, app-ondersteuning en plug-ins, en het verandert met de staat van de Mac.
- Apple, [Opslagruimte vrijmaken op de Mac](https://support.apple.com/en-us/102624). Bijgewerkt op 16 oktober 2026. Systeemgegevens (of Ander) is alles dat niet bij een specifiekere categorie hoort. Veilige modus wist sommige systeemcaches.
- Apple, [Over lokale Time Machine-snapshots](https://support.apple.com/en-us/102154). Bijgewerkt op 6 juli 2026. Een snapshot wordt genomen vóór een macOS-update.
- Apple, [Over Spotlight-indexeren](https://support.apple.com/en-us/102321). Bijgewerkt op 25 augustus 2026. Indexeren draait opnieuw na een software-update.
- Apple Community, [System Data 700GB after Tahoe 26.2 upgrade](https://discussions.apple.com/thread/256239409) en [How to fix System Data taking up 150GB?](https://discussions.apple.com/thread/256265577). Losse meldingen, geen enquête.
- Apple, [Back-ups van je iPhone, iPad en iPod touch lokaliseren en beheren](https://support.apple.com/en-us/108809). Bijgewerkt op 20 oktober 2026. Het MobileSync-pad, en een back-up verwijderen vanuit Finder. Een verwijderde back-up kan niet worden hersteld.
