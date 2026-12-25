---
title: Wat een Mac-opschoner nooit mag verwijderen
description: Een Mac-opschoner moet elk bestand benoemen, zeggen van wie het is, en het naar de prullenbak verplaatsen. Foto's, sleutels, mail en een database vermomd als cache blijven staan.
date: 2026-12-10
updated: 2026-12-24
---

Foto's, mail, sleutels en wachtwoordkluizen zijn geen junk. Een map genaamd Cache is geen cache als hij een database bevat. De test is saai: de opschoner moet het bestand benoemen en zeggen van wie het is. Een gigabytecijfer zonder pad ernaast is geen reden om iets te verwijderen. Verwijderde bestanden gaan naar de prullenbak.

## Bestanden die een opschoner moet weigeren

De eigen opslaggids van Apple trekt de lijn. Systeemgegevens is een restrij: logboeken, caches, virtuele-geheugenbestanden, lettertypen, app-ondersteuningsbestanden, plug-ins. [Die categorie kun je niet beheren.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Je beheert je eigen bestanden in Finder, of in de app die ze maakte. Een opschoner die "Systeemgegevens" als één aangevinkte klomp aanbiedt, is al over die lijn, omdat hij je niet kan vertellen welk bestand hij bedoelt. De kaart van die rij staat in [Wat Systeemgegevens op je Mac is, en hoe je het verkleint](/nl/articles/what-system-data-on-your-mac-is-made-of/).

De prullenbak is een andere regel, uit het opslagartikel van Apple in plaats van de paragraaf over Systeemgegevens. Een bestand daarheen verplaatsen [maakt de ruimte niet vrij](https://support.apple.com/en-us/102624) totdat je hem leegt. Vervelend, als je de gigabytes nu wilde. Het is ook waarom je het bestand kunt terugzetten. Een tool die direct verwijdert, kan de ruimte onmiddellijk claimen, en dan valt er niets meer te herstellen.

Deze blijven staan, ook als een scan ze vond. De lijst is degene die de verwijderbewaking van LightMac gebruikt. Hij wordt gecontroleerd als het plan wordt gemaakt, en opnieuw direct voordat iets wordt verplaatst. Als het bestand ertussenin veranderde, blijft het staan. Als de lijst van open bestanden niet kan worden gelezen, wordt er niets verplaatst.

| Laat dit met rust | Waarom |
| --- | --- |
| Documenten, Bureaublad, Afbeeldingen, Muziek, Films, Openbaar | Dit zijn jouw bestanden. Een opschoner die ze aanbiedt, mikt op het verkeerde ding. |
| Bibliotheken voor Foto's, Muziek, TV en iMovie, waar ze ook staan | Een `.photoslibrary` is de bibliotheek, ook als hij niet in Afbeeldingen staat. |
| Mail, Berichten, agenda's, contacten en accountgegevens | Ze wonen onder `~/Library` en zien er technisch uit. Ze zijn de mail en de berichten. |
| Sleutelhangers, `~/.ssh`, `~/.gnupg`, wachtwoordkluizen, `~/.aws`, `~/.kube` | Zo log je in. Het verliezen is geen cache opnieuw opbouwen. |
| Back-ups van iPhone en iPad | `~/Library/Application Support/MobileSync` is een kopie van de telefoon. |
| iCloud Drive en Cloudopslag | Deze mappen zijn wat macOS synchroniseert. |
| Browserprofielen | Geschiedenis, opgeslagen logins, bladwijzers. Daarin zijn alleen mappen die echt caches zijn (Cache, Code Cache, GPUCache en de service-worker-cache) eerlijk spel. |
| De prullenbak | Hem legen is een aparte beslissing. Een opschoning mag die niet nemen. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | Dat is macOS. |

Alles buiten je thuismap, inclusief `/Library` en `/Applications`, valt ook buiten een opschoning met één klik. De enige uitzondering zijn je eigen tijdelijke bestanden, die macOS in `/var/folders` bewaart. Een app verwijderen is een ander werk, en het moet nog steeds elke rest benoemen.

## Is het veilig om ~/Library/Caches te verwijderen?

Ja, voor een app die niet draait. `~/Library/Caches` is echt een cache. Apple behandelt het zo, en een app hoort het verlies te overleven. De eerste start daarna is trager. Dat zijn de hele kosten. Je ruilde schijfruimte voor een wachttijd. Op de pagina van Apple over een trage Mac staan een volle schijf, geheugen, een app die niet op de machine past, openstaande apps en Schijfhulpprogramma. [Een opschoner staat niet op de lijst.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` is anders. Apps bewaren daar databases. Een map met "Cache" in de naam, naast een SQLite-bestand, een Realm-bestand, een KeePass-database (`.kdbx`), of een LevelDB-tabel (`.ldb`, waarmee veel Electron-apps hun eigen gegevens opslaan), is niet veilig om weg te vegen vanwege de naam.

LightMac laat die map voor jou om te beslissen. Hij wordt getoond. Hij is niet aangevinkt. Als de scan de hele map niet kan lezen, of de map te groot is om het controleren af te maken, gebeurt hetzelfde: hij blijft niet-aangevinkt. "Waarschijnlijk prima" gokken is hoe een mailarchief of chathistorie junk wordt genoemd.

Schijfimages en installerpakketten krijgen dezelfde behandeling als ze buiten `~/Library` staan: `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw`, en de rest. Een pakket kan een download zijn die je opnieuw kunt halen. Het kan ook de enige kopie zijn van iets dat je bouwde. De opschoning met één klik mag niet kiezen.

Nog twee dingen die mensen op een ontwikkel-Mac tegenkomen, en die niet in diezelfde klik thuishoren. Een projectmap met niet-gecommitte git-wijzigingen blijft voor jou om te kiezen. Zo ook lokale AI-modellen (Ollama, LM Studio, een Hugging Face-cache). Ze zijn groot, ze kunnen opnieuw worden gedownload, en het zijn nog steeds geen logboeken. Oude `node_modules`-bomen zijn een aparte lijst, met hun eigen knop, omdat een ontbrekende lockfile betekent dat ze misschien niet terugkomen.

## Hoe weet ik of een Mac-opschoner veilig is?

Kijk naar één rij.

Een pad dat je herkent is een begin. Een reden is de volgende regel: cache die teruggroeit, installer voor een app die je al hebt, rest van een app die weg is. "Systeemjunk" en "200 GB aan rommel" zijn geen redenen. Ze zijn de categorie waarvan Apple je al vertelde dat je die niet als categorie moet beheren.

Niets op die lijst hoort voor je aangevinkt te zijn als het verliezen ervan echte gegevens kost. Logboeken, tijdelijke bestanden en caches waar niets opnieuw hoeft te worden opgebouwd, kunnen dat wel. Bestanden die je misschien nog wilt, kunnen dat niet. De opschoning met één klik van LightMac neemt ongebruikte items mee, en de app vinkt ook recent gebruikte caches aan die vanzelf terugkomen. Review-items staan op een tweede lijst. Jij opent die. Jij vinkt ze aan. De knop die je al indrukte, bevat ze niet.

Kijk dan waar het bestand heen gaat. De prullenbak, met een manier om het terug te zetten, is het minimum.

Een echte cache legen geeft je schijfruimte terug. De app besteedt dan tijd aan het opnieuw opbouwen van die cache. Het maakt de Mac niet sneller. Als de machine traag is en de schijf half leeg is, is de oorzaak één van de controles in [Waarom is mijn Mac traag?](/nl/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Bronnen

- Apple, [Opslaginstellingen veranderen op de Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Systeemgegevens kan "niet worden beheerd" als categorie.
- Apple, [Opslagruimte vrijmaken op de Mac](https://support.apple.com/en-us/102624). Bijgewerkt op 16 oktober 2026. De prullenbak behoudt de bytes totdat je hem leegt.
- Apple, [Als je Mac traag loopt](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
