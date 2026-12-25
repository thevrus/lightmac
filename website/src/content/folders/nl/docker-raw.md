---
title: "Kan ik Docker.raw verwijderen? Waarom het enorm lijkt en niet krimpt"
description: Nee. Docker.raw is de hele schijfimage van Docker Desktop, dus het verwijderen ervan verliest elke image, container en volume. Finder toont de maximale grootte, niet wat het gebruikt.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: Nee. Het bevat elke image, container en volume in Docker Desktop. Snoei in plaats daarvan vanuit Docker.
comesBack: Images en buildcache komen terug met een pull of een build. Volumes en alles wat je in containers maakte, niet.
lightmac: Alleen review, en geen deel van Opschonen. LightMac verwijdert Docker.raw of volumes nooit. Het kan twee nauwe prune-commando's voor je uitvoeren.
---

Nee, verwijder Docker.raw niet. Op een Mac bewaart Docker Desktop zijn Linux-containers en -images in één grote schijfimagebestand, en dat bestand is de hele opslag van Docker. Verwijder het en elke image, container en volume gaat ermee weg. Als je de ruimte wilt, snoei dan vanuit Docker en lees eerst de echte grootte van het bestand.

## Waar staat Docker.raw op een Mac?

De Mac-FAQ van Docker geeft `~/Library/Containers/com.docker.docker/Data/vms/0/data` als de map, met `Docker.raw` erin. De huidige locatie wordt getoond in Instellingen onder VM-bronnen, en je kunt die daar veranderen met Schijfimagelocatie en Toepassen. Docker waarschuwt tegen het verplaatsen van het bestand in Finder, omdat Docker Desktop het uit het oog kan verliezen.

Het pad kan op je Mac verschillen als de schijfimagelocatie werd veranderd, dus controleer Instellingen voordat je in Finder kijkt. De Mac waarop we maten heeft geen Docker geïnstalleerd, dus deze pagina heeft geen eigen groottmeting.

## Waarom toont Finder een enorme Docker.raw?

Finder, en veel andere tools, rapporteren de maximale grootte van het bestand, niet de ruimte die het gebruikt. De schijfimage groeit terwijl je hem gebruikt. Het eigen voorbeeld van Docker is een bestand dat ongeveer 2.3 GB op schijf gebruikt tegen een maximum van 64 GB. Een Docker.raw die Finder 64 GB noemt, kan een kleine fractie daarvan innemen.

Om het echte cijfer te zien, voer dit uit in de gegevensmap:

```
ls -klsh Docker.raw
```

Het eerste getal is de blokken die echt worden gebruikt. Voor wat er in de image zit, gebruik je `docker system df -v`.

## Waarom krimpt het bestand niet nadat ik heb gesnoeid?

Snoeien maakt ruimte vrij in de Linux-schijf, en Docker moet die ruimte dan teruggeven aan de Mac. De FAQ van Docker zegt dat het verwijderen van images ruimte vrijmaakt, maar ruimte wordt niet automatisch vrijgemaakt als bestanden binnen draaiende containers worden verwijderd, en dat de host een paar minuten kan nodig hebben om de verandering te tonen.

Om Docker te vragen ruimte terug te geven, geeft de FAQ dit commando:

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Controleer het resultaat met `ls -klsh Docker.raw` en niet met het maximumgrootte-cijfer van Finder.

## Wat verwijdert docker system prune?

Standaard verwijdert het gestopte containers, netwerken die geen container gebruikt, dangling images en ongebruikte buildcache. Het vraagt eerst om bevestiging. Volumes worden bewaard, tenzij je een vlag toevoegt.

| Commando | Wat het verwijdert |
| --- | --- |
| `docker system df` | Niets. Het toont ruimte gebruikt door images, containers, volumes en buildcache |
| `docker image prune` | Alleen dangling images. `-a` voegt elke image toe die geen container gebruikt |
| `docker builder prune` | Buildcache. `--filter until=168h` beperkt hem tot cache ouder dan een week |
| `docker system prune` | Gestopte containers, ongebruikte netwerken, dangling images, buildcache |
| `docker system prune --volumes` | Het bovenstaande, plus anonieme volumes die geen container gebruikt |

Volumes is waar databases en andere gegevens leven, dus laat ze buiten beschouwing, tenzij je weet wat elk bevat. Vermeld ze eerst met `docker volume ls`. Docker houdt ze buiten de standaard-snoei, zodat belangrijke gegevens niet per ongeluk worden verwijderd.

## Hoe maak ik Docker.raw voorgoed kleiner?

De grootte van de schijfimage verlagen in Instellingen onder VM-bronnen stelt een nieuw maximum in. De FAQ van Docker is duidelijk over de kosten: het verlagen van het maximum verwijdert de huidige schijfimage, en alle containers en images gaan verloren. Maak een back-up van alles wat je nodig hebt eerst, en exporteer alle volumengegevens die je belangrijk vindt.

Dus de volgorde is: voer `docker system df` uit, snoei wat terug te winnen is, voer het reclaim-commando uit, en controleer dan de echte grootte. Pas grootte aan alleen als je accepteert Docker vanaf leeg te starten.

## Wat LightMac doet met Docker

Docker staat in review, en niets ervan zit in Opschonen met één klik. Het scherm Ontwikkelaar > Docker van LightMac toont wat de eigen snoei van Docker zou vrijmaken, gelezen uit `docker system df`. Eén knop voert exact `docker builder prune -f --filter until=168h` en `docker image prune -f` uit, en niets anders. Het vraagt eerst, omdat die snoei van Docker zelf is en permanent: geen prullenbak, geen Ongedaan maken. Het verwijdert Docker.raw of volumes nooit.

De schijfimages van OrbStack, Colima, Lima, Tart, minikube en Podman zijn beschermd en worden nooit verwijderd. Opschonen in de app neemt de lokale Buildx-cache op `~/.docker/buildx/cache` mee, ook als die recent is gebruikt. Het commando `clm` wacht tot hij 3 dagen ongebruikt is. Docker Model Runner-modellen in `~/.docker/models` wachten in review, aangezien `docker model pull` ze opnieuw haalt. Bestanden die LightMac zelf verwijdert, gaan naar de prullenbak, en Ongedaan maken zet ze terug. De volledige lijst staat op [Wat LightMac opschoont](/nl/safety/).

De gegevens van Docker zijn slechts één van de grote opslagen. [Ollama-modellen](/nl/folders/ollama-models/) en [Hugging Face-downloads](/nl/folders/huggingface-cache/) komen ook alleen terug door opnieuw te downloaden, en [de cache van Homebrew](/nl/folders/homebrew-cache/) is de goedkope. De wachttijd per stuk staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Docker, [Veelgestelde vragen voor Docker Desktop voor Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Pad van schijfimage, maximum versus echte grootte, reclaim-commando, aanpassen van grootte.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). Wat het verwijdert, en `--volumes`.
- Docker, [Ongebruikte Docker-objecten snoeien](https://docs.docker.com/engine/manage-resources/pruning/). Snoeien van images, containers, volumes en buildcache, en `until`-filters.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` voor detail.
- Docker, [Docker Desktop-instellingen](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Schijfimagelocatie en limiet voor schijfgebruik.
