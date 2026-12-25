---
title: "Dove Ollama conserva i modelli su un Mac e posso eliminarli?"
description: Ollama conserva i modelli in ~/.ollama/models. Rimuovine uno con ollama rm e scaricalo di nuovo in seguito. Non eliminare file a mano e OLLAMA_MODELS sposta la cartella.
date: 2026-12-18
path: ~/.ollama/models
safe: Sì, una volta accettato il nuovo download. Usa ollama rm, non il Finder, così i record di Ollama restano corretti.
comesBack: Sì, con ollama pull. L'attesa è il download e i modelli sono grandi.
lightmac: Solo revisione. I modelli non sono mai nella Pulizia con un clic. Pulizia nell'app prende i log Ollama e le sue cache dell'app.
measured: 46 GB in ~/.ollama/models su uno dei nostri Mac, tre modelli da 7.7 GB, 18 GB e 23 GB (dicembre 2026)
---

Ollama conserva i modelli in `~/.ollama/models` su un Mac. Puoi rimuoverne uno qualsiasi, perché `ollama pull` ne scarica di nuovo uno. Usa `ollama rm` per questo, così l'elenco di Ollama resta in passo con il disco.

## Dove Ollama conserva i suoi modelli?

Le FAQ di Ollama danno `~/.ollama/models` su macOS. Su uno dei nostri Mac quella cartella conteneva 46 GB per tre modelli, da 7.7 GB, 18 GB e 23 GB, e `ollama list` mostrava tutti modificati per ultima volta due mesi prima. Dentro vi abbiamo visto cartelle `blobs` e `manifests`. I blob sono file chiamati per hash, quindi non puoi dire dal Finder quale modello possiede quale file.

## Come vedo e rimuovo i modelli?

```
ollama list
ollama rm MODEL
```

`ollama list` mostra ciascun modello con la sua dimensione e quando è stato modificato. Il testo di aiuto di `ollama rm` recita "Remove a model" e prende uno o più nomi di modello, quindi `ollama rm gemma4` è la forma che usa la documentazione CLI di Ollama.

Per recuperarne uno:

```
ollama pull MODEL
```

## Posso eliminare a mano i file nella cartella blobs?

Non farlo. I nomi dei blob sono hash e i tuoi manifest puntano ad essi. Un file che rimuovi a mano può lasciare un modello che appare ancora in `ollama list` e non riesce a girare. `ollama rm` rimuove un modello tramite Ollama, che sa cosa possiede. Non siamo riusciti a trovare la documentazione Ollama su come i blob sono condivisi tra modelli, quindi lasciamo fuori quel dettaglio e diciamo solo questo: usa il comando.

## Come sposto i modelli su un'altra unità?

Imposta `OLLAMA_MODELS` sulla cartella che desideri. Le FAQ Ollama dicono che se esegui Ollama come app macOS, imposta le variabili di ambiente con `launchctl`, poi riavvia l'app:

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Copia o riscarica i modelli nella nuova cartella, perché la nuova posizione parte vuota. Dopo uno spostamento, la vecchia `~/.ollama/models` è la cartella da svuotare.

## Vale la pena rimuovere modelli che uso raramente?

Di solito, sì, se sei a corto di spazio. Tre modelli hanno occupato 46 GB su quel Mac e ciascuno è a un download di dimensione nota di distanza. Un modello che hai aperto la settimana scorsa non è quello da rimuovere. Un modello di due mesi fa che non hai eseguito da allora sì.

| Cosa | Dove | Ritorna |
| --- | --- | --- |
| Modelli | `~/.ollama/models` | `ollama pull MODEL`, un download completo |
| Log | `~/.ollama/logs` | Scritti di nuovo mentre Ollama gira |
| Cache dell'app | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | Ricostruite dall'app |

## Cosa fa LightMac con Ollama

I modelli sono in revisione. Sono grandi e non una cache, quindi LightMac li mostra e aspetta che tu scelga. I log Ollama in `~/.ollama/logs` sono junk e vanno nella Pulizia con un clic. Pulizia nell'app prende le cache dell'app in `~/Library/Caches/com.electron.ollama` e `~/Library/Caches/ollama`, anche usate di recente. Il comando `clm` aspetta che siano inutilizzate da 3 giorni. Tutto ciò che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto. L'elenco completo è in [Cosa pulisce LightMac](/it/safety/).

Anche altre cartelle di modelli locali funzionano allo stesso modo: [Modelli LM Studio](/it/folders/lm-studio-models/) e [la cache Hugging Face](/it/folders/huggingface-cache/) aspettano entrambi te. Se esegui anche il runner dei modelli di Docker, vedi [Docker.raw](/it/folders/docker-raw/). L'attesa per ogni cartella da sviluppatore è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Ollama, [FAQ](https://docs.ollama.com/faq). Posizione dei modelli su macOS, `OLLAMA_MODELS` e impostazione delle variabili con `launchctl` per l'app Mac.
- Ollama, [Riferimento CLI](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` e `ollama rm --help`, eseguiti localmente. Elenco dei comandi e riga di utilizzo di `rm`.
