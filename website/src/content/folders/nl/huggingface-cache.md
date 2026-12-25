---
title: "Kan ik de Hugging Face-cache verwijderen? Waar modellen en tokens wonen"
description: Ja. ~/.cache/huggingface/hub bevat modellen en datasets die opnieuw kunnen worden gedownload. Gebruik hf cache rm om ze te verwijderen, en laat het tokenbestand in de map erboven met rust.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Ja voor hub, datasets en xet, die bij volgend gebruik opnieuw downloaden. Nee voor het tokenbestand ernaast.
comesBack: Ja. De volgende keer dat een bibliotheek om een model of dataset vraagt, downloadt het die opnieuw.
lightmac: Alleen review. hub, datasets en xet worden vermeld, nooit in Opschonen met één klik, en het tokenbestand staat nooit in de lijst.
measured: Leeg op een van onze Macs in december 2026 (0 bytes)
---

Ja, je kunt verwijderen wat er in de Hugging Face-cache staat. `~/.cache/huggingface/hub` bevat modellen en datasets die opnieuw downloaden de volgende keer dat iets erom vraagt. Het ene bestand dat je moet bewaren, is het token, dat in de map erboven staat.

## Waar bewaart Hugging Face modellen op een Mac?

Standaard in `~/.cache/huggingface/hub`. De docs van Hugging Face noemen de map erboven `HF_HOME`, en zeggen dat hij je token en de cache bevat. Als `XDG_CACHE_HOME` is ingesteld en `HF_HOME` niet, wordt de thuismap `$XDG_CACHE_HOME/huggingface`.

| Map of bestand | Variabele | Wat het bevat |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | De ouder van alles hieronder |
| `hub` | `HF_HUB_CACHE` | Modellen, datasets en spaces van de Hub |
| `datasets` | `HF_DATASETS_CACHE` | Datasets geladen door de bibliotheek `datasets` |
| `xet` | `HF_XET_CACHE` | Upload-shards en staginggegevens van de Xet-opslaglaag |
| `assets` | `HF_ASSETS_CACHE` | Bestanden die andere bibliotheken in de cache bewaren, zoals voorverwerkte gegevens |
| `token` | `HF_TOKEN_PATH` | Je toegangstoken |

De cache op de Mac die we maten was leeg, dus er is geen groottcijfer voor. Modellen zijn routinematig elk meerdere GB, wat waarom deze map een kijk waard is op een Mac die `transformers` of `diffusers` heeft gedraaid.

## Hoe zie ik wat er in de cache staat?

```
hf cache ls
```

Standaard groepeert het per repository en drukt het de grootte, de laatste toegang en de laatste wijzigingstijd af. Voeg `--revisions` toe om elke snapshot te vermelden. Filters nemen groottes en leeftijden, zoals `--filter "size>1GB"` en `--filter "accessed>30d"`. `--sort size:desc` zet de grootste eerst.

## Hoe verwijder ik een deel ervan veilig?

Gebruik `hf cache rm`. Het neemt een repo zoals `model/bert-base-cased` of een revisie-hash, vraagt voordat het verwijdert, en heeft een preview:

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

Het verwijdert permanent, dus er is geen prullenbakstap. Om alles te legen dat gedurende een jaar niet is gebruikt, combineren de docs het met `ls`:

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

Om één bestand te verwijderen, zoals een enkele GGUF-kwantisatie, geef je een `hf://`-bestandURI door. Hugging Face zegt dat het bestand opnieuw wordt gedownload als het de volgende keer nodig is.

`hf cache prune` verwijdert revisies waar geen branch of tag naar wijst, achtergebleven `.incomplete`-bestanden van onderbroken downloads, en gedeelde blobs die geen gecachte repo gebruikt. Het neemt ook `--dry-run`.

## Waarom staat de cachemap vol symlinks?

In elke repo-map bevatten `snapshots` symlinks die wijzen naar bestanden in `blobs`. Een bestand dat in twee revisies hetzelfde is, wordt één keer bewaard. Daarom kan het verwijderen van een snapshotmap met de hand de blobs achterlaten, en daarom is `hf cache rm` de betere route. Het verwijdert blobs alleen als geen andere gecachte revisie ze gebruikt. Hugging Face schrijft ook een bestand `CACHEDIR.TAG`, zodat back-uptools weten dat de map opnieuw downloadbaar is.

## Kan ik de xet-map verwijderen?

Ja. De gids van Hugging Face zegt dat om de ruimte die Xet gebruikt terug te winnen, of om een cacheprobleem te debuggen, je de map `xet` helemaal kunt verwijderen. Hij bevat shards en staginggegevens voor uploads, en gedownloade bestanden blijven in `hub`. Als een upload werd onderbroken, moet hij misschien opnieuw beginnen.

## Kan ik het tokenbestand verwijderen?

Dat kan, maar dan ben je uitgelogd en zullen gated of privé-modellen niet downloaden totdat je opnieuw inlogt. LightMac vermeldt het nooit. Het bestand is `~/.cache/huggingface/token`, of waar `HF_TOKEN_PATH` heen wijst. Als `HF_TOKEN` in je omgeving is ingesteld, heeft die waarde voorrang boven het bestand.

## Wat LightMac doet met de Hugging Face-cache

`~/.cache/huggingface/hub`, `datasets` en `xet` staan in review. Ze worden getoond met hun groottes en wachten tot jij kiest, aangezien een groot model een trage download is. Ze zijn geen deel van Opschonen met één klik. Het tokenbestand staat nooit in de lijst. Alles wat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. De volledige lijst staat op [Wat LightMac opschoont](/nl/safety/).

Als je modellen lokaal draait, heb je waarschijnlijk meer dan één opslag: [Ollama](/nl/folders/ollama-models/) en [LM Studio](/nl/folders/lm-studio-models/) bewaren elk hun eigen kopie van een model dat je hier ook ophaalde. De wachttijd per stuk staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- Hugging Face, [Caching begrijpen](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Standaardlocatie, mapindeling, `hf cache ls`, `rm`, `prune`, de map `xet`, `CACHEDIR.TAG`.
- Hugging Face, [Omgevingsvariabelen](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
