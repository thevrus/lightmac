---
title: "Posso eliminare la cache Hugging Face? Dove vivono modelli e token"
description: Sì. ~/.cache/huggingface/hub contiene modelli e dataset riscaricabili. Usa hf cache rm per rimuoverli e lascia stare il file token nella cartella sopra.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Sì per hub, datasets e xet, che vengono scaricati di nuovo al prossimo utilizzo. No per il file token accanto a loro.
comesBack: Sì. Alla prossima volta che una libreria richiede un modello o un dataset lo scarica di nuovo.
lightmac: Solo revisione. hub, datasets e xet sono elencati, mai nella Pulizia con un clic, e il file token non è mai nell'elenco.
measured: Vuota su uno dei nostri Mac a dicembre 2026 (0 bytes)
---

Sì, puoi eliminare ciò che c'è nella cache Hugging Face. `~/.cache/huggingface/hub` contiene modelli e dataset che vengono scaricati di nuovo alla prossima volta che qualcosa li richiede. L'unico file da conservare è il token, che si trova nella cartella sopra di essa.

## Dove Hugging Face conserva i modelli su un Mac?

Per impostazione predefinita in `~/.cache/huggingface/hub`. La documentazione di Hugging Face chiama la cartella sopra di essa `HF_HOME` e dice che contiene il tuo token e la cache. Se `XDG_CACHE_HOME` è impostato e `HF_HOME` no, la home diventa `$XDG_CACHE_HOME/huggingface`.

| Cartella o file | Variabile | Cosa contiene |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | Il genitore di tutto quanto segue |
| `hub` | `HF_HUB_CACHE` | Modelli, dataset e spazi dell'Hub |
| `datasets` | `HF_DATASETS_CACHE` | Dataset caricati dalla libreria `datasets` |
| `xet` | `HF_XET_CACHE` | Shard di caricamento e dati di staging dallo strato di archiviazione Xet |
| `assets` | `HF_ASSETS_CACHE` | File che altre librerie mettono in cache, come dati preelaborati |
| `token` | `HF_TOKEN_PATH` | Il tuo token di accesso |

La cache sul Mac che abbiamo misurato era vuota, quindi non c'è una cifra di dimensione per essa. I modelli sono comunemente di diversi GB ciascuno, motivo per cui questa cartella vale uno sguardo su un Mac che ha eseguito `transformers` o `diffusers`.

## Come vedo cosa c'è nella cache?

```
hf cache ls
```

Per impostazione predefinita raggruppa per repository e stampa dimensione, ultimo accesso e ultima modifica. Aggiungi `--revisions` per elencare ogni snapshot. I filtri accettano dimensioni ed età, come `--filter "size>1GB"` e `--filter "accessed>30d"`. `--sort size:desc` mette i più grandi per primi.

## Come elimino in sicurezza una parte di essa?

Usa `hf cache rm`. Prende un repo come `model/bert-base-cased` o un hash di revisione, chiede prima di eliminare e ha un'anteprima:

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

Elimina in modo permanente, quindi non c'è un passaggio nel Cestino. Per svuotare tutto ciò che non è usato da un anno, la documentazione lo combina con `ls`:

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

Per rimuovere un singolo file, come una singola quantizzazione GGUF, passa un URI file `hf://`. Hugging Face dice che il file viene scaricato di nuovo quando serve di nuovo.

`hf cache prune` rimuove le revisioni a cui nessun ramo o tag punta, file `.incomplete` residui da download interrotti e blob condivisi che nessun repo in cache usa. Accetta anche `--dry-run`.

## Perché la cartella cache è piena di collegamenti simbolici?

Dentro ogni cartella repo, `snapshots` contiene collegamenti simbolici che puntano a file in `blobs`. Un file uguale in due revisioni è conservato una sola volta. Per questo eliminare una cartella snapshot a mano può lasciare i blob dietro e perché `hf cache rm` è la via migliore. Elimina i blob solo quando nessun'altra revisione in cache li usa. Hugging Face scrive anche un file `CACHEDIR.TAG` così gli strumenti di backup sanno che la cartella è riscaricabile.

## Posso eliminare la cartella xet?

Sì. La guida Hugging Face dice che per recuperare lo spazio che usa Xet o per debuggare un problema di cache puoi rimuovere del tutto la directory `xet`. Contiene shard e dati di staging per i caricamenti e i file scaricati restano in `hub`. Se un caricamento è stato interrotto potrebbe dover ricominciare.

## Posso eliminare il file token?

Puoi, ma allora fai logout e i modelli gated o privati non verranno scaricati finché non fai di nuovo login. LightMac non lo elenca mai. Il file è `~/.cache/huggingface/token`, o ovunque punti `HF_TOKEN_PATH`. Se `HF_TOKEN` è impostato nel tuo ambiente, quel valore ha precedenza sul file.

## Cosa fa LightMac con la cache Hugging Face

`~/.cache/huggingface/hub`, `datasets` e `xet` sono in revisione. Vengono mostrati con le loro dimensioni e aspettano che tu li scelga, poiché un modello grande è un download lento. Non fanno parte della Pulizia con un clic. Il file token non è mai nell'elenco. Tutto ciò che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto. L'elenco completo è in [Cosa pulisce LightMac](/it/safety/).

Se esegui modelli localmente probabilmente hai più di un archivio: [Ollama](/it/folders/ollama-models/) e [LM Studio](/it/folders/lm-studio-models/) conservano ciascuno la propria copia di un modello che hai scaricato anche qui. L'attesa per ciascuno è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Hugging Face, [Comprendere la cache](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Posizione predefinita, layout delle cartelle, `hf cache ls`, `rm`, `prune`, la directory `xet`, `CACHEDIR.TAG`.
- Hugging Face, [Variabili di ambiente](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
