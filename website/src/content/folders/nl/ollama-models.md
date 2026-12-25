---
title: "Waar bewaart Ollama modellen op een Mac, en kan ik ze verwijderen?"
description: Ollama bewaart modellen in ~/.ollama/models. Verwijder er een met ollama rm en haal hem later opnieuw op. Verwijder bestanden niet met de hand, en OLLAMA_MODELS verplaatst de map.
date: 2026-12-18
path: ~/.ollama/models
safe: Ja, zodra je de download opnieuw accepteert. Gebruik ollama rm, niet Finder, zodat de eigen records van Ollama correct blijven.
comesBack: Ja, met ollama pull. De wachttijd is de download, en de modellen zijn groot.
lightmac: Alleen review. Modellen staan nooit in Opschonen met één klik. Opschonen in de app neemt Ollama-logboeken en zijn app-caches mee.
measured: 46 GB in ~/.ollama/models op een van onze Macs, drie modellen van 7.7 GB, 18 GB en 23 GB (december 2026)
---

Ollama bewaart modellen in `~/.ollama/models` op een Mac. Je kunt elk ervan verwijderen, omdat `ollama pull` er een opnieuw downloadt. Gebruik daarvoor `ollama rm`, zodat de eigen lijst van Ollama in de pas blijft met de schijf.

## Waar bewaart Ollama zijn modellen?

De FAQ van Ollama geeft `~/.ollama/models` op macOS. Op een van onze Macs bevatte die map 46 GB voor drie modellen, van 7.7 GB, 18 GB en 23 GB, en `ollama list` toonde ze allemaal twee maanden eerder voor het laatst gewijzigd. Erin zagen we mappen `blobs` en `manifests`. De blobs zijn bestanden benoemd met een hash, dus je kunt in Finder niet zien welk model welk bestand bezit.

## Hoe zie en verwijder ik modellen?

```
ollama list
ollama rm MODEL
```

`ollama list` toont elk model met zijn grootte en wanneer het werd gewijzigd. De helptekst van `ollama rm` luidt "Remove a model" en neemt één of meer modelnamen, dus `ollama rm gemma4` is de vorm die de CLI-docs van Ollama gebruiken.

Om er een terug te krijgen:

```
ollama pull MODEL
```

## Kan ik bestanden in de blobs-map met de hand verwijderen?

Doe dat niet. De blobnamen zijn hashes, en je manifests wijzen ernaar. Een bestand dat je met de hand verwijdert, kan een model achterlaten dat nog steeds verschijnt in `ollama list` en faalt om te draaien. `ollama rm` verwijdert een model via Ollama, dat weet wat het bezit. We konden de documentatie van Ollama over hoe blobs tussen modellen worden gedeeld niet vinden, dus we laten dat detail weg en zeggen alleen dit: gebruik het commando.

## Hoe verplaats ik de modellen naar een andere schijf?

Stel `OLLAMA_MODELS` in op de map die je wilt. De FAQ van Ollama zegt dat als je Ollama als macOS-app draait, je omgevingsvariabelen instelt met `launchctl`, en daarna de app herstart:

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Kopieer of haal de modellen opnieuw op naar de nieuwe map, omdat de nieuwe locatie leeg begint. Na een verplaatsing is de oude `~/.ollama/models` de map om te legen.

## Is het de moeite waard modellen te verwijderen die ik zelden gebruik?

Meestal ja, als je weinig ruimte hebt. Drie modellen namen 46 GB in op die Mac, en elk is een download van bekende grootte weg. Een model dat je vorige week opende, is niet degene om te verwijderen. Een model van twee maanden geleden dat je sindsdien niet draaide, is dat wel.

| Wat | Waar | Komt terug |
| --- | --- | --- |
| Modellen | `~/.ollama/models` | `ollama pull MODEL`, een volledige download |
| Logboeken | `~/.ollama/logs` | Opnieuw geschreven terwijl Ollama draait |
| App-caches | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | Opnieuw opgebouwd door de app |

## Wat LightMac doet met Ollama

Modellen staan in review. Ze zijn groot en geen cache, dus LightMac toont ze en wacht tot je kiest. De logboeken van Ollama in `~/.ollama/logs` zijn junk en gaan in Opschonen met één klik. Opschonen in de app neemt de app-caches in `~/Library/Caches/com.electron.ollama` en `~/Library/Caches/ollama` mee, ook recent gebruikte. Het commando `clm` wacht tot ze 3 dagen ongebruikt zijn. Alles wat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. De volledige lijst staat op [Wat LightMac opschoont](/nl/safety/).

Andere mappen met lokale modellen werken op dezelfde manier: [LM Studio-modellen](/nl/folders/lm-studio-models/) en [de Hugging Face-cache](/nl/folders/huggingface-cache/) wachten beide op jou. Als je ook de modelrunner van Docker draait, zie [Docker.raw](/nl/folders/docker-raw/). De wachttijd per ontwikkelmap staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Ollama, [FAQ](https://docs.ollama.com/faq). Modellocatie op macOS, `OLLAMA_MODELS`, en variabelen instellen met `launchctl` voor de Mac-app.
- Ollama, [CLI-referentie](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` en `ollama rm --help`, lokaal uitgevoerd. Commando-lijst en de gebruiksregel van `rm`.
