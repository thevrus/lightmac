---
title: "Waar bewaart LM Studio modellen, en kan ik ze verwijderen?"
description: Ja. LM Studio bewaart modellen in ~/.lmstudio/models, één map per uitgever en model. Download ze opnieuw met lms get, en verander de map in Mijn modellen.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Ja, zodra je de download opnieuw accepteert. Verwijder een model uit Mijn modellen, of verwijder zijn map.
comesBack: Ja, met lms get of de downloader in de app. De wachttijd is de download.
lightmac: Alleen review. Modellen staan nooit in Opschonen met één klik. Opschonen in de app neemt serverlogboeken en app-caches mee.
measured: Leeg op een van onze Macs in december 2026 (8 KB)
---

LM Studio bewaart gedownloade modellen in `~/.lmstudio/models`, en ja, je kunt ze verwijderen. Elk downloadt opnieuw uit de app of met `lms get`. Ze zijn groot, dus de echte kosten zijn de wachttijd, en de map is het waard om te controleren als je weinig ruimte hebt.

## Waar staat de modellenmap van LM Studio?

De importgids van LM Studio toont de indeling als `~/.lmstudio/models/`, daarna een uitgeversmap, een modelmap, en het modelbestand erin. Het voorbeeld ervan is `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. Die indeling volgt hoe modellen van Hugging Face worden benoemd.

De docs van LM Studio vermelden het standaardpad niet als regel, dus controleer het tabblad Mijn modellen voor de map die jouw kopie gebruikt. Het tabblad is ook waar de map wordt veranderd. Op de Mac die we maten was `~/.lmstudio/models` 8 KB en leeg, dus we hebben geen groottcijfer.

LightMac kijkt ook op een tweede plek, `~/.cache/lm-studio/models`. Dat pad is een detail van LightMac en komt niet uit de docs van LM Studio.

## Hoe vermeld ik de modellen op schijf?

```
lms ls
```

De CLI-docs van LM Studio beschrijven het als het vermelden van de modellen die naar je machine zijn gedownload, met grootte, architectuur en parameters. `lms ls --detailed` toont meer per model, `--llm` en `--embedding` filteren op soort, en `--json` is voor scripts.

## Hoe download ik een model opnieuw?

```
lms get <model>
```

De docs beschrijven `lms get` als zoeken en downloaden. Voeg `@` en een kwantisatie toe om er een te kiezen, bijvoorbeeld `llama-3.1-8b@q4_k_m`. `--gguf` en `--mlx` beperken de keuzes tot één formaat. Zonder modelnaam toont het aanbevelingen van het personeel.

## Hoe verwijder ik een model?

Verwijder het in de app, of verwijder zijn map onder de modellenmap. We vonden geen `lms`-commando voor het verwijderen van een model in de CLI-docs van LM Studio, waarvan de lijst van lokale modellen chat, get, import, load, ls en ps dekt. Dus we kunnen je er geen heen wijzen.

## Hoe verander ik de modellenmap?

De downloadgids van LM Studio zegt dat je de modellenmap verandert in het tabblad Mijn modellen. Verplaats de bestaande uitgeversmappen naar de nieuwe map in dezelfde indeling, of download opnieuw. `lms ls` leest de map die je daar instelt.

## Wat schrijft LM Studio nog meer?

| Wat | Waar | Komt terug |
| --- | --- | --- |
| Modellen | `~/.lmstudio/models` | Opnieuw downloaden |
| Serverlogboeken | `~/.lmstudio/server-logs` | Geschreven terwijl de server draait |
| App-caches | In `~/Library/Caches` | Opnieuw opgebouwd door de app |

Chats zijn een andere map, `~/.lmstudio/conversations`, volgens de chatdocs van LM Studio. Het zijn je eigen gegevens en geen cache.

## Wat LightMac doet met LM Studio

Modellen in `~/.lmstudio/models` en `~/.cache/lm-studio/models` staan in review. LightMac toont ze en wacht op jou, omdat elk een grote download is. Serverlogboeken in `~/.lmstudio/server-logs` zijn junk en gaan in Opschonen met één klik, en Opschonen in de app neemt de app-caches mee, ook recent gebruikte. Het commando `clm` wacht tot ze 3 dagen ongebruikt zijn. Alles wat LightMac verwijdert, gaat naar de prullenbak, en Ongedaan maken zet het terug. De volledige lijst staat op [Wat LightMac opschoont](/nl/safety/).

Een model dat je ook elders ophaalde, neemt twee keer ruimte in: zie [Ollama-modellen](/nl/folders/ollama-models/) en [de Hugging Face-cache](/nl/folders/huggingface-cache/). De wachttijd per ontwikkelmap staat in [Ontwikkelaarsbestanden op een Mac: wat je kunt verwijderen, en wat terugkomt](/nl/articles/what-developer-files-on-a-mac-come-back/).

## Bronnen

- LM Studio, [Modellen importeren](https://lmstudio.ai/docs/app/advanced/import-model). De indeling `~/.lmstudio/models/`.
- LM Studio, [Een LLM downloaden](https://lmstudio.ai/docs/app/basics/download-model). De modellenmap veranderen in Mijn modellen.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) en [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Vlaggen en gebruik.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). De lijst met `lms`-commando's.
- LM Studio, [Chat](https://lmstudio.ai/docs/app/basics/chat). De conversatiemap.
