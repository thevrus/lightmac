---
title: "File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna"
description: DerivedData, simulatori, node_modules e immagini Docker soprattutto ritornano. Archivi, volumi e un lockfile mancante no. Ecco l'attesa per ciascuno.
date: 2026-12-10
updated: 2026-12-18
---

La maggior parte delle grandi cartelle da sviluppatore su un Mac ritorna. La domanda utile è quanto aspetti e quali cartelle non sono una cache. DerivedData si ricostruisce alla prossima compilazione. Un albero `node_modules` ritorna da un lockfile. Un archivio Xcode non ritorna. Non ritorna nemmeno un volume Docker o un progetto senza lockfile.

## Posso eliminare DerivedData di Xcode?

Sì. `~/Library/Developer/Xcode/DerivedData` è output di build: prodotti compilati, l'indice, log e checkout dei pacchetti. Il tuo codice sorgente, la tua cronologia git e i tuoi archivi non sono lì dentro.

Xcode 27 ha aggiunto una voce di menu Elimina Derived Data. Nel [laboratorio Xcode WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), uno spettatore ha ringraziato il team per questo, dopo anni di eliminazione manuale della cartella. La risposta del team Xcode vale la pena conservarla: finire lo spazio su disco è un motivo reale per farlo, e lo è anche una build bloccata. Hanno anche detto di non pensare che dovresti doverlo fare. Eliminarla è spesso una soluzione alternativa a un bug, tuo o loro, e se lo stesso fallimento ritorna dovresti inviare loro un rapporto invece di farne un'abitudine.

Usa quel menu per il progetto che hai aperto. Se invece svuoti la cartella nel Finder, chiudi prima Xcode. La prossima build di ogni progetto è una build completa e l'indicizzazione ricomincia da capo. Questo è tutto il costo.

Se il progetto stesso non esiste più, non c'è nulla da ricostruire. LightMac tratta quella cartella DerivedData come junk per questo motivo. Una cartella il cui progetto è ancora sul disco è il caso con l'attesa.

## Posso eliminare DeviceSupport iOS e gli archivi Xcode?

DeviceSupport, sì. Gli archivi, no. `~/Library/Developer/Xcode/iOS DeviceSupport` (e la cartella watchOS accanto) contiene simboli di debug per i dispositivi che hai collegato. Collega di nuovo lo stesso dispositivo e Xcode li copia di nuovo. È un'attesa, non un file perso.

Gli archivi sono l'altra cartella nella stessa area e non sono una cache. Un archivio è una build che hai esportato o caricato. La nota di LightMac su quella riga è "Build che hai distribuito; conserva quelle che potresti dover debuggare." Buttane via una solo quando sei sicuro che non ti serviranno mai più i simboli di quella build. Nulla la ricrea.

## Posso eliminare i simulatori iOS?

Solo quelli che non possono più avviarsi, a meno che tu non sappia cosa c'è sugli altri. Un dispositivo simulatore, sotto `~/Library/Developer/CoreSimulator/Devices`, contiene le app e i dati che vi hai messo. È più vicino a un telefono che a una cache. LightMac lascia un simulatore che può ancora avviarsi da scegliere a te. Uno che simctl riporta come non disponibile, il cui runtime non è installato, non può mai avviarsi. Quello è sicuro da trattare come cold.

I runtime stessi sono grandi. Rimuovine uno da cui non fai più l'avvio da Xcode o con `simctl`, un runtime alla volta. Non trascinare la cartella CoreSimulator nel Cestino. Elencare ciò che è installato legge soltanto:

```
xcrun simctl runtime list
```

## Posso eliminare node_modules?

Sì, se il progetto ha un lockfile. Una cartella `node_modules` sono le dipendenze installate di un progetto. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) richiede un `package-lock.json` (o `npm-shrinkwrap.json`), rimuove il contenuto esistente di `node_modules` e installa esattamente ciò che dice il lockfile. Non scriverà un nuovo lockfile. Yarn, pnpm e Bun hanno lockfile propri e fanno lo stesso lavoro. L'attesa è l'installazione e richiede la rete la prima volta che i pacchetti non sono già in cache.

Nessun lockfile accanto al progetto significa che nulla può rimettere quell'albero com'era. LightMac non offre quella cartella. Anche un progetto il cui lockfile ha modifiche non committate resta per te. L'elenco delle dipendenze è una sua schermata, con un proprio pulsante. La Pulizia con un clic prende le cartelle di un progetto solo quando nessun file nel progetto è cambiato da 90 giorni e nulla lo ha aperto. I dettagli sono in [Posso eliminare node_modules in vecchi progetti?](/it/folders/node-modules/).

La cache di download del gestore di pacchetti è una cartella diversa: la cache di npm, quella di Yarn, lo store di pnpm. La prossima installazione la riempie di nuovo. Eliminare la cache non elimina il `node_modules` del progetto ed eliminare `node_modules` non svuota la cache. Anche dieci copie di un albero possono condividere blocchi disco, quindi un titolo che somma le loro dimensioni non è lo spazio che recuperi.

## Come libero spazio Docker senza perdere dati?

Immagini e cache di build ritornano alla prossima volta che fai pull o build. I volumi no. Contengono database e altri dati che hai creato dentro Docker. `docker system df` mostra ciò che è recuperabile. `docker system prune` rimuove container fermati, reti inutilizzate, immagini pendenti e cache di build e chiede prima. Lascia i volumi fuori da quel comando.

Il file immagine disco, `Docker.raw`, non è una di queste cose. Il Finder può mostrarne la dimensione massima invece dei byte che usa ed eliminarlo butta via ogni immagine e container. Quella distinzione è in [Perché l'archiviazione del Mac resta piena anche dopo aver eliminato file](/it/articles/why-mac-storage-numbers-disagree/). Chiudere Docker quando hai finito è la questione di velocità, in [Perché il mio Mac è lento?](/it/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Dove Ollama conserva i modelli e posso eliminarli?

[Ollama conserva i modelli in `~/.ollama/models`](https://docs.ollama.com/faq) su un Mac, a meno che `OLLAMA_MODELS` punti altrove. `ollama ls` li elenca. `ollama rm` rimuove un modello. Usalo invece di eliminare file nella cartella a mano. I modelli ritornano con `ollama pull`. Sono grandi e non sono log. LightMac non li mette nella pulizia con un clic.

Hugging Face conserva la cache hub in `~/.cache/huggingface/hub` per impostazione predefinita. La cartella sopra di essa, `~/.cache/huggingface`, è `HF_HOME` e [Hugging Face dice che quella cartella contiene il tuo token e la cache.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) Il file token è `~/.cache/huggingface/token`. Elimina un modello dalla cache hub o con `hf cache rm`. Lascia il file token dov'è.

## L'attesa, in una tabella

| Cosa | Ritorna? | L'attesa |
| --- | --- | --- |
| DerivedData, progetto ancora sul disco | Sì, alla prossima build | Una build completa e un nuovo indice |
| DerivedData, progetto scomparso | Nulla da ricostruire | Nessuna |
| Simboli di supporto dispositivi | Sì, alla prossima volta che colleghi quel dispositivo | La copia che fa Xcode |
| Archivi | No | Conserva qualsiasi build che potresti ancora dover debuggare |
| Simulatore che può ancora avviarsi | I dati che contiene sono tuoi | La tua decisione |
| Simulatore il cui runtime è scomparso | Solo se reinstalli quel runtime | Un download di più gigabyte |
| `node_modules` con un lockfile | Sì | `npm ci`, o l'equivalente per Yarn, pnpm o Bun |
| `node_modules` senza lockfile | No | Lascialo stare |
| Cache npm, Yarn o pnpm | Sì, alla prossima installazione | Un download |
| Immagini Docker e cache di build | Sì, al prossimo pull o build | Il download o la build |
| Volumi Docker | No | Lasciali stare |
| Modelli Ollama o Hugging Face | Sì, un download | Spesso lungo. Il token Hugging Face resta |

Ogni cartella ha una sua pagina, con il percorso esatto, i comandi e cosa ne fa LightMac, sotto [Cartelle](/it/folders/).

Se una riga dice che la cartella non ritorna, non appartiene a una pulizia con un clic. I file che un pulitore deve rifiutare anche quando si trovano accanto a una cache sono in [Cosa un pulitore per Mac non deve mai eliminare](/it/articles/what-a-mac-cleaner-must-never-delete/).

## Fonti

- Apple, [Laboratorio di gruppo Xcode Tips and Tricks](https://developer.apple.com/videos/play/wwdc2026/8013/), sessione WWDC26 8013. Il menu Elimina Derived Data e perché il team Xcode preferirebbe che tu non ne avessi bisogno.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Richiede un lockfile, rimuove il contenuto esistente di `node_modules`, non riscrive il lockfile.
- Ollama, [FAQ: dove sono conservati i modelli](https://docs.ollama.com/faq). Su macOS, `~/.ollama/models`.
- Hugging Face, [Variabili di ambiente](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` contiene il token e la cache. Predefinito `~/.cache/huggingface`.
- Documentazione Docker, [FAQ per Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Cosa rimuove `docker system prune` e cosa distrugge l'eliminazione dell'immagine disco.
