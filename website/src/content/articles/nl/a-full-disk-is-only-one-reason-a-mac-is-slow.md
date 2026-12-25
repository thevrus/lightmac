---
title: Waarom is mijn Mac traag? Een volle schijf is maar één reden
description: Een trage Mac heeft een lijst van oorzaken, en een opschoner staat er niet op. Zo onderscheid je een volle schijf van geheugendruk, inlogobjecten, Spotlight en een virtuele machine.
date: 2026-12-10
updated: 2026-12-11
---

Apple noemt vijf redenen waarom een Mac traag loopt. Een opschoner staat er niet bij. Te weinig ruimte op de opstartschijf, een app die meer geheugen nodig heeft, een app die niet op deze Mac past, openstaande apps, of een probleem met de schijf. Een cache legen geeft schijfruimte terug. De app bouwt de cache opnieuw op als hij de volgende keer opent.

## Welke controle past bij de vertraging

Doe één ding dat je kunt herhalen: open hetzelfde project, wissel dezelfde apps, laad hetzelfde bestand. Kijk dan wat je ziet.

| Wat je opmerkt | Kijk hier | Wat Apple zegt te doen |
| --- | --- | --- |
| Opslag is bijna vol, en opslaan of installeren hapert | Systeeminstellingen, Algemeen, Opslag | Verplaats bestanden naar een andere schijf, of verwijder bestanden die je niet meer nodig hebt |
| Wisselen tussen apps hapert, en de Geheugengrafiek is geel of rood | Activiteitenweergave, Geheugen | Stop een app die je niet gebruikt. Rood betekent dat de Mac meer RAM nodig heeft |
| De eerste minuut na het inloggen is het trage deel | Inlogobjecten en extensies | Zet objecten uit die je niet wilt. Houd Shift eenmalig ingedrukt om zonder in te loggen |
| Spotlight zegt Indexeren, en de ventilatoren of de schijf blijven bezig | Het Spotlight-venster (Command-Space) | Laat het met rust. Op een grote schijf kan dit uren duren, of dagen |
| Eén programma is bezig, en Docker of een andere virtuele machine staat open | Activiteitenweergave, CPU | Stop dat programma als je ermee klaar bent |

De rijen hieronder zijn die controles, met het deel dat een opschoner niet kan zien.

## Maakt een volle schijf een Mac traag?

Ja, als de opstartschijf bijna vol is. [Apple zet de opstartschijf op de eerste plaats.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) Als er niet genoeg vrije ruimte is, verplaats dan bestanden elders heen en verwijder wat je niet meer nodig hebt. Opslaginstellingen kunnen ook aanbieden om bestanden in iCloud te bewaren en naar grote bestanden te verwijzen. Apple publiceert geen percentage dat als "genoeg" geldt. Een schijf van 256 GB en een schijf van 2 TB zijn niet hetzelfde probleem bij hetzelfde percentage vol.

Dit is de ene plek waar ruimte en snelheid elkaar raken. [Swap is ruimte op de opstartschijf](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) die werd gebruikt om gegevens uit het RAM te verplaatsen en terug te halen. Een Mac die zowel weinig geheugen als weinig schijfruimte heeft, heeft nergens om die gegevens te bewaren. Ruimte maken versnelt de machine dan wel, omdat de schijf de beperking was.

Leeg de prullenbak als je op die bytes rekent. Totdat je dat doet, [worden ze nog steeds gebruikt.](https://support.apple.com/en-us/102624) Wat je niet moet verwijderen terwijl je die ruimte maakt, staat in [Wat een Mac-opschoner nooit mag verwijderen](/nl/articles/what-a-mac-cleaner-must-never-delete/).

## Maakt RAM vrijmaken een Mac sneller?

Nee. Apple zegt dat vrij geheugen een Mac op zichzelf niet sneller maakt. Open Activiteitenweergave, klik op Geheugen, en lees de grafiek onderaan voordat je naar een andere waarde kijkt. [Zo leest Apple het:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Groen: de Mac gebruikt zijn RAM efficiënt.
- Geel: hij heeft uiteindelijk misschien meer RAM nodig.
- Rood: hij heeft meer RAM nodig.

Dezelfde gids zegt dat vrij of ongebruikt geheugen de computer op zichzelf niet sneller maakt. macOS haalt zijn prestaties uit het geheugen dat het heeft. In Cachebestanden worden bestanden bewaard in anders ongebruikt geheugen, zodat een app opnieuw openen sneller gaat. Ze blijven staan totdat iets ze overschrijft.

Een hulpprogramma dat "RAM vrijmaakt", gooit die cachebestanden gewoon weg. Het getal gaat omhoog. Bij de volgende start betaal je de kosten die Apple probeerde te vermijden. Stop de app die echt groot is. Als de druk rood blijft bij het werk dat je elke dag doet, heeft de Mac meer geheugen nodig, of minder werk tegelijk. Op Apple silicon kun je RAM over het algemeen niet later toevoegen. Op de pagina van Apple staat dat je Option ingedrukt houdt, Systeeminformatie opent, op Geheugen klikt en Uitbreidbaar geheugen leest.

Het scherm Mijn Mac van LightMac gebruikt hetzelfde kernelsignaal, in drie woorden. Normaal: volop ruimte voor de apps die je open hebt staan. Bezig: macOS knijpt het geheugen samen om bij te blijven, en er valt nog niets te doen. Krap: apps kunnen vertragen, en er een paar sluiten helpt. Het leegt het geheugen niet voor je.

## Waarom is mijn Mac traag direct na het inloggen?

Een Mac die de eerste minuut traag is en daarna prima loopt, is vaak nog bezig met openen wat je hem vroeg te openen. Inlogobjecten zijn apps, documenten, mappen en servers. App-achtergrondactiviteit is de lijst van apps die mogen werken terwijl ze niet open staan: controleren op updates, synchroniseren.

Beide lijsten staan in Systeeminstellingen, Algemeen, [Inlogobjecten en extensies.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Verwijder een inlogobject door het te selecteren en op de verwijderknop te klikken. Om een keer in te loggen zonder deze objecten, [houd je Shift ingedrukt](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) terwijl je op Inloggen klikt, of houd Shift ingedrukt tijdens de opstartvoortgangsbalk als je het inlogvenster nooit ziet. Laat Shift los als het bureaublad verschijnt. Dat overslaan geldt voor één keer inloggen. Het verandert de lijst niet. Launch agents, daemons en resten van verwijderde apps zijn een aparte lijst, in [Wat er met je Mac start naast Apple](/nl/articles/what-starts-with-your-mac-besides-apple/).

LightMac kan laten zien wat er met de Mac start, inclusief resten van apps die je al hebt verwijderd. De lijst is alleen-lezen. Een object uitschakelen is nog steeds dat scherm in Systeeminstellingen.

## Vertraagt Spotlight-indexeren mijn Mac?

Spotlight bouwt een privé-index op de Mac. [De pagina van Apple](https://support.apple.com/en-us/102321), bijgewerkt op 25 augustus 2026, zegt dat indexeren plaatsvindt als je de Mac voor het eerst instelt, na een software-update, en als gegevens veranderen: een nieuwe app, nieuwe mail, nieuwe berichten. Op veel gegevens kan dit uren duren, of dagen. Latere updates gaan sneller. Het is eerder klaar als je de Mac niet gebruikt, hij op stroom staat, en hij op wifi of Ethernet zit.

Terwijl dat gebeurt, druk je op Command-Space. Een indexeerregel boven aan het Spotlight-venster betekent dat dit de taak is. Laat het met rust.

Een map die de hele dag verandert, houdt de index aan het bijwerken, omdat Apple zegt dat de index wordt bijgewerkt als gegevens veranderen. Builduitvoer en afhankelijkhedenmappen zijn dat soort mappen. Wat terugkomt, en wat niet, staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/). De vertraging hoort bij het werk dat ze herschrijft, niet bij een cache die je kunt weggooien.

De eerste paar minuten na het inloggen zijn makkelijk verkeerd te lezen. Howard Oakley logde de processen van Spotlight ongeveer 11 minuten na het inloggen op een Mac mini M4 Pro met macOS 26.2, op 10 februari 2026, en vond het drukke deel vooral op de efficiëntiecores, met de dagelijkse XProtect-scans en een initiële Time Machine-back-up in hetzelfde venster. [Zijn notities staan hier.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) Een uitbarsting van `mdworker` direct nadat je inlogt, is op zichzelf geen gebroken index.

## Maakt Docker een Mac traag?

Dat kan, terwijl zijn virtuele machine draait. Docker Desktop op een Mac voert containers uit in een Linux virtuele machine. [De instellingen](https://docs.docker.com/desktop/settings-and-maintenance/settings/) geven die VM standaard de helft van het geheugen van de Mac. Activiteitenweergave toont dan één proces voor de hele gast. Je ziet de database erin niet als eigen rij.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) staat standaard aan. Nadat er een tijdje geen containers hebben gedraaid (5 minuten, tenzij je dat hebt veranderd), stopt Docker de VM. Docker zegt dat dit het CPU- en geheugengebruik van de host met 2 GB of meer verlaagt. Een maanpictogram op het statuspictogram van Docker betekent dat de VM gestopt is. Commando's die een container starten, wekken hem, en de eerste duurt ongeveer 3 tot 10 seconden.

Als Resource Saver uit staat, of een container nog draait, blijft de VM omhoog en besteedt de Mac dat geheugen, of je nu naar Docker kijkt of niet. Stop Docker Desktop als het werk klaar is. Dat is de snelheidsfix. De schijfimage van Docker verwijderen is een andere, destructieve handeling: [de Mac-FAQ van Docker](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) zegt dat het verlagen van de maximale grootte van de schijfimage de image verwijdert, en daarmee elke container en image. Andere tools rapporteren ook de maximale grootte van dat bestand, niet de ruimte die het gebruikt. Hoe die opslaggetallen uit elkaar lopen, staat in [Waarom Mac-opslag vol blijft nadat je bestanden verwijdert](/nl/articles/why-mac-storage-numbers-disagree/).

## Maakt een Mac opschonen hem sneller?

Alleen als de schijf te vol was. Een opschoning geeft schijfruimte terug, als de bestanden echte caches, oude logboeken of installers waren die je opnieuw kunt downloaden. Het geeft snelheid alleen terug in het geval hierboven, toen de opstartschijf te vol was om te werken. Een Mac met een halflege schijf en een rode Geheugengrafiek wordt niet sneller doordat een opschoner `~/Library/Caches` verwijderde. Hij krijgt een tragere volgende start van de apps waarvan je de caches verwijderde.

Zoek uit welke rij in de tabel past bij de Mac voor je. Verander dat ene ding. Herhaal dezelfde taak. Als er niets veranderde, was die rij de verkeerde oorzaak.

## Bronnen

- Apple, [Als je Mac traag loopt](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [Geheugengebruik bekijken in Activiteitenweergave](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). Swap, cachebestanden en de Geheugendrukgrafiek.
- Apple, [Controleren of je Mac meer RAM nodig heeft](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Groen, geel en rood, en de notitie dat vrij geheugen op zichzelf geen snellere Mac betekent.
- Apple, [Opslagruimte vrijmaken op de Mac](https://support.apple.com/en-us/102624). Bijgewerkt op 16 oktober 2026.
- Apple, [Inlogobjecten en extensies](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Objecten automatisch openen bij het inloggen](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Het overslaan met de Shift-toets.
- Apple, [Over Spotlight-indexeren](https://support.apple.com/en-us/102321). Bijgewerkt op 25 augustus 2026.
- Howard Oakley, [In de achtergrond: Spotlight-indexeren](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10 februari 2026.
- Docker Docs, [Je Docker Desktop-instellingen veranderen](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Geheugenlimiet staat standaard op de helft van het geheugen van de host.
- Docker Docs, [Resource Saver-modus](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Docker Docs, [Veelgestelde vragen voor Docker Desktop voor Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). De schijfimage, en wat het verlagen van de maximale grootte ervan verwijdert.
