---
title: "Posso eliminare Docker.raw? Perché sembra enorme e non si riduce"
description: No. Docker.raw è l'intera immagine disco di Docker Desktop, quindi eliminarla fa perdere ogni immagine, container e volume. Il Finder ne mostra la dimensione massima, non ciò che usa.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: No. Contiene ogni immagine, container e volume in Docker Desktop. Fai prune da dentro Docker invece.
comesBack: Immagini e cache di build ritornano con un pull o una build. Volumi e tutto ciò che hai creato dentro i container no.
lightmac: Solo revisione e non fa parte di Pulizia. LightMac non elimina mai Docker.raw o i volumi. Può eseguire per te due comandi prune ristretti.
---

No, non eliminare Docker.raw. Su un Mac, Docker Desktop conserva i suoi container e le sue immagini Linux in un unico grande file immagine disco e quel file è l'intero archivio di Docker. Eliminalo e ogni immagine, container e volume va con esso. Se vuoi lo spazio, fai prune da dentro Docker e leggi prima la dimensione reale del file.

## Dove si trova Docker.raw su un Mac?

Le FAQ Mac di Docker indicano `~/Library/Containers/com.docker.docker/Data/vms/0/data` come cartella, con `Docker.raw` al suo interno. La posizione corrente è mostrata in Impostazioni sotto Risorse VM e puoi cambiarla lì con Posizione immagine disco e Applica. Docker sconsiglia di spostare il file nel Finder, perché Docker Desktop può perderne traccia.

Il percorso può differire sul tuo Mac se la posizione dell'immagine disco è stata cambiata, quindi controlla Impostazioni prima di cercare nel Finder. Il Mac che abbiamo misurato non ha Docker installato, quindi questa pagina non ha una misurazione di dimensione propria.

## Perché il Finder mostra un Docker.raw enorme?

Il Finder, e molti altri strumenti, riportano la dimensione massima del file, non lo spazio che usa. L'immagine disco cresce man mano che la usi. L'esempio di Docker stesso è un file che usa circa 2.3 GB su disco contro un massimo di 64 GB. Un Docker.raw che il Finder chiama 64 GB può occupare una piccola frazione di ciò.

Per vedere la cifra reale, esegui questo nella cartella dati:

```
ls -klsh Docker.raw
```

Il primo numero sono i blocchi effettivamente usati. Per ciò che sta dentro l'immagine, usa `docker system df -v`.

## Perché il file non si riduce dopo che faccio prune?

Il prune libera spazio dentro il disco Linux e Docker deve poi restituire quello spazio al Mac. Le FAQ di Docker dicono che eliminare immagini libera spazio, ma lo spazio non viene liberato automaticamente quando i file vengono eliminati dentro container in esecuzione e che l'host può impiegare qualche minuto a mostrare il cambiamento.

Per chiedere a Docker di restituire spazio, le FAQ danno questo comando:

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Controlla il risultato con `ls -klsh Docker.raw` e non con la cifra di dimensione massima del Finder.

## Cosa rimuove docker system prune?

Per impostazione predefinita rimuove container fermati, reti non usate da un container, immagini pendenti e cache di build inutilizzata. Chiede conferma prima. I volumi sono conservati a meno che tu non aggiunga un flag.

| Comando | Cosa rimuove |
| --- | --- |
| `docker system df` | Nulla. Mostra lo spazio usato da immagini, container, volumi e cache di build |
| `docker image prune` | Solo immagini pendenti. `-a` aggiunge ogni immagine che nessun container usa |
| `docker builder prune` | Cache di build. `--filter until=168h` la limita alla cache più vecchia di una settimana |
| `docker system prune` | Container fermati, reti inutilizzate, immagini pendenti, cache di build |
| `docker system prune --volumes` | quanto sopra, più volumi anonimi che nessun container usa |

I volumi sono dove vivono database e altri dati, quindi lasciali fuori a meno che tu non sappia cosa contiene ciascuno. Elencali prima con `docker volume ls`. Docker li tiene fuori dal prune predefinito così i dati importanti non vengono eliminati per caso.

## Come rendo Docker.raw più piccolo per sempre?

Abbassare la dimensione dell'immagine disco in Impostazioni sotto Risorse VM imposta un nuovo massimo. Le FAQ di Docker sono chiare sul costo: ridurre il massimo elimina l'immagine disco corrente e tutti i container e le immagini vanno persi. Fai prima il backup di ciò che ti serve ed esporta qualsiasi dato di volume a cui tieni.

Quindi l'ordine è: esegui `docker system df`, fai prune di ciò che è recuperabile, esegui il comando di recupero, poi controlla la dimensione reale. Ridimensiona solo se accetti di partire da vuoto con Docker.

## Cosa fa LightMac con Docker

Docker è in revisione e nulla di esso fa parte della Pulizia con un clic. La schermata Sviluppatore > Docker di LightMac mostra cosa libererebbe il prune proprio di Docker, letto da `docker system df`. Un pulsante esegue esattamente `docker builder prune -f --filter until=168h` e `docker image prune -f`, e nient'altro. Chiede prima, perché quel prune è di Docker stesso e permanente: niente Cestino, niente Annulla. Non elimina mai Docker.raw o i volumi.

Le immagini disco di OrbStack, Colima, Lima, Tart, minikube e Podman sono protette e mai rimosse. Pulizia nell'app prende la cache locale Buildx in `~/.docker/buildx/cache`, anche se usata di recente. Il comando `clm` aspetta che sia inutilizzata da 3 giorni. I modelli Docker Model Runner in `~/.docker/models` aspettano in revisione, poiché `docker model pull` li scarica di nuovo. I file che LightMac rimuove da sé vanno nel Cestino e Annulla li rimette al loro posto. L'elenco completo è in [Cosa pulisce LightMac](/it/safety/).

I dati di Docker sono solo uno dei grandi archivi. [Modelli Ollama](/it/folders/ollama-models/) e [download Hugging Face](/it/folders/huggingface-cache/) ritornano anche solo scaricandoli di nuovo, e [la cache di Homebrew](/it/folders/homebrew-cache/) è quella economica. L'attesa per ciascuno è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Docker, [FAQ per Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Percorso dell'immagine disco, dimensione massima rispetto a quella effettiva, comando di recupero, ridimensionamento.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). Cosa rimuove e `--volumes`.
- Docker, [Fare prune di oggetti Docker inutilizzati](https://docs.docker.com/engine/manage-resources/pruning/). Prune di immagini, container, volumi e cache di build e filtri `until`.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` per i dettagli.
- Docker, [Impostazioni di Docker Desktop](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Posizione dell'immagine disco e limite di utilizzo del disco.
