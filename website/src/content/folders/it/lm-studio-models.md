---
title: "Dove LM Studio conserva i modelli e posso eliminarli?"
description: Sì. LM Studio conserva i modelli in ~/.lmstudio/models, una cartella per editore e modello. Scaricali di nuovo con lms get e cambia la cartella in My Models.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Sì, una volta accettato il nuovo download. Rimuovi un modello da My Models o elimina la sua cartella.
comesBack: Sì, con lms get o con il downloader nell'app. L'attesa è il download.
lightmac: Solo revisione. I modelli non sono mai nella Pulizia con un clic. Pulizia nell'app prende i log del server e le cache dell'app.
measured: Vuota su uno dei nostri Mac a dicembre 2026 (8 KB)
---

LM Studio conserva i modelli scaricati in `~/.lmstudio/models` e sì, puoi eliminarli. Ciascuno viene scaricato di nuovo dall'app o con `lms get`. Sono grandi, quindi il costo reale è l'attesa, e la cartella vale un controllo se sei a corto di spazio.

## Dov'è la cartella dei modelli LM Studio?

La guida all'importazione di LM Studio mostra il layout come `~/.lmstudio/models/`, poi una cartella editore, una cartella modello e il file del modello dentro. Il suo esempio è `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. Quel layout segue come sono nominati i modelli da Hugging Face.

La documentazione di LM Studio non indica il percorso predefinito come regola, quindi controlla la scheda My Models per la cartella che usa la tua copia. La scheda è anche dove la cartella viene cambiata. Sul Mac che abbiamo misurato, `~/.lmstudio/models` era di 8 KB e vuota, quindi non abbiamo una cifra di dimensione.

LightMac guarda anche in un secondo posto, `~/.cache/lm-studio/models`. Quel percorso è un dettaglio di LightMac e non proviene dalla documentazione di LM Studio.

## Come elenco i modelli su disco?

```
lms ls
```

La documentazione CLI di LM Studio lo descrive come l'elenco dei modelli scaricati sulla tua macchina, con dimensione, architettura e parametri. `lms ls --detailed` mostra di più per modello, `--llm` e `--embedding` filtrano per tipo e `--json` è per gli script.

## Come scarico di nuovo un modello?

```
lms get <model>
```

La documentazione descrive `lms get` come ricerca e download. Aggiungi `@` e una quantizzazione per sceglierne una, per esempio `llama-3.1-8b@q4_k_m`. `--gguf` e `--mlx` limitano le scelte a un formato. Senza nome di modello mostra raccomandazioni scelte dallo staff.

## Come elimino un modello?

Eliminalo nell'app o rimuovi la sua cartella sotto la directory dei modelli. Non abbiamo trovato un comando `lms` per rimuovere un modello nella documentazione CLI di LM Studio, il cui elenco dei modelli locali copre chat, get, import, load, ls e ps. Quindi non possiamo indicartene uno.

## Come cambio la directory dei modelli?

La guida al download di LM Studio dice che cambi la directory dei modelli nella scheda My Models. Sposta le cartelle editore esistenti nella nuova directory con lo stesso layout o scarica di nuovo. `lms ls` legge la cartella che imposti lì.

## Cos'altro scrive LM Studio?

| Cosa | Dove | Ritorna |
| --- | --- | --- |
| Modelli | `~/.lmstudio/models` | Scarica di nuovo |
| Log del server | `~/.lmstudio/server-logs` | Scritti mentre il server gira |
| Cache dell'app | In `~/Library/Caches` | Ricostruite dall'app |

Le chat sono una cartella diversa, `~/.lmstudio/conversations`, secondo la documentazione chat di LM Studio. Sono dati tuoi e non una cache.

## Cosa fa LightMac con LM Studio

I modelli in `~/.lmstudio/models` e `~/.cache/lm-studio/models` sono in revisione. LightMac li mostra e aspetta te, perché ciascuno è un download grande. I log del server in `~/.lmstudio/server-logs` sono junk e vanno nella Pulizia con un clic e Pulizia nell'app prende le cache dell'app, anche usate di recente. Il comando `clm` aspetta che siano inutilizzate da 3 giorni. Tutto ciò che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto. L'elenco completo è in [Cosa pulisce LightMac](/it/safety/).

Un modello che hai scaricato anche altrove occupa spazio due volte: vedi [Modelli Ollama](/it/folders/ollama-models/) e [la cache Hugging Face](/it/folders/huggingface-cache/). L'attesa per ogni cartella da sviluppatore è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- LM Studio, [Importare modelli](https://lmstudio.ai/docs/app/advanced/import-model). Il layout `~/.lmstudio/models/`.
- LM Studio, [Scaricare un LLM](https://lmstudio.ai/docs/app/basics/download-model). Cambiare la directory dei modelli in My Models.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) e [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Flag e utilizzo.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). L'elenco dei comandi `lms`.
- LM Studio, [Chat](https://lmstudio.ai/docs/app/basics/chat). La cartella delle conversazioni.
