---
title: Perché l'archiviazione del Mac resta piena anche dopo aver eliminato file
description: Il Cestino, lo spazio eliminabile e un'immagine disco sparsa cambiano ciascuno cosa significa "libero". Ecco quale numero di archiviazione del Mac puoi davvero liberare oggi.
date: 2026-12-10
updated: 2026-12-11
---

L'archiviazione può chiamare tre cose diverse "usate". Solo una è spazio che puoi liberare oggi. Il Cestino trattiene ancora i suoi file. Lo spazio eliminabile è conteggiato come disponibile e come usato. Un'immagine disco sparsa può sembrare grande quanto il suo limite mentre usa molto meno. Leggili separatamente.

## Perché eliminare file non ha liberato spazio?

Spostare un file nel Cestino non libera il disco. [Apple dice che lo spazio ritorna quando svuoti il Cestino.](https://support.apple.com/en-us/102624) Fino ad allora l'Archiviazione ha ragione a continuare a contare quei file e una pulizia che si è fermata al Cestino non ha finito il lavoro che il numero sullo schermo implica.

Guarda nel Cestino prima di svuotarlo. Lo scopo di quell'attesa è che puoi rimettere un file al suo posto. LightMac mette lì ciò che rimuove, quindi "liberato" nell'app è spazio che ritorna quando il Cestino viene svuotato, non quando la pulizia finisce. Dopo 7 giorni LightMac elimina ciò che Pulizia ha spostato, a meno che tu non lo disattivi nelle Impostazioni.

## Perché un programma di installazione dice che il disco è pieno quando il Finder mostra spazio?

[Apple separa due parole che le persone trattano come una sola.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) Spazio libero è spazio fisicamente aperto. Spazio disponibile è spazio libero più cache eliminabili. Gli stessi byte possono essere disponibili e usati allo stesso tempo.

Per questo il Finder può sembrare ampio mentre un programma di installazione dice che il disco è pieno. Il programma di installazione ha chiesto spazio fisicamente libero. L'Archiviazione ha risposto con lo spazio disponibile, eliminabili inclusi. Nessun numero è un guasto. Sono risposte a domande diverse.

Non svuoti "eliminabile" come una cartella. macOS lo rilascia quando un download, una copia o un'installazione richiede lo spazio. Inseguirlo con un pulitore, come se fosse un mucchio di junk con un percorso, è come le persone finiscono per eliminare qualcosa che non è mai stato una cache. Cosa non toccare mentre fai spazio reale è in [Cosa un pulitore per Mac non deve mai eliminare](/it/articles/what-a-mac-cleaner-must-never-delete/).

## Come elimino gli snapshot locali di Time Machine?

Time Machine conserva snapshot locali sul Mac così puoi ripristinare un file quando il disco di backup è scollegato. [La pagina di Apple](https://support.apple.com/en-us/102154), aggiornata il 6 luglio 2026, dice che il disco di avvio riceve uno snapshot circa una volta all'ora, conservato per 24 ore, più uno snapshot dell'ultimo backup riuscito finché non serve spazio, più uno fatto prima di un aggiornamento macOS.

La stessa pagina dice che il Mac conta lo spazio degli snapshot come archiviazione disponibile. Gli snapshot non dovrebbero bloccare un download, una copia o un'installazione. Time Machine li elimina man mano che invecchiano e quando qualcos'altro richiede lo spazio. Su un disco con ampio spazio libero, gli è permesso di restare.

Se li vuoi via subito, i passaggi di Apple stessa non usano il Terminale. Apri le impostazioni di Time Machine (Impostazioni di Sistema, Generali, Time Machine su macOS Ventura e successivi). Fai clic su Opzioni, scegli Manualmente da Frequenza dei backup e fai clic su Fine. Aspetta qualche minuto. Riattiva la pianificazione. Time Machine ricorda ancora i dischi di backup.

Puoi guardare prima. In Utility Disco, scegli Vista, poi Mostra snapshot APFS e seleziona il volume di avvio. La tabella ha una colonna Tipo. Uno snapshot di Time Machine e uno snapshot di sistema non sono la stessa riga. Questo articolo non darà un comando che elimina ogni snapshot sul disco. Elencarli basta a vedere se ne esiste qualcuno:

```
tmutil listlocalsnapshots /
```

Quel comando legge soltanto.

## Perché Docker.raw è così grande?

Docker Desktop conserva container e immagini Linux in un'unica immagine disco sul Mac. [Le FAQ Mac di Docker](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) dicono che altri strumenti possono mostrare la dimensione massima di quel file, non lo spazio che sta usando. Impostazioni, Risorse, Avanzate mostra entrambe le cifre: il tetto e ciò che l'immagine consuma davvero.

Il Finder è spesso lo strumento che mostra il tetto. Un file che lì sembra enorme può usarne una frazione. Eliminarlo nel Finder butta via la macchina Linux: immagini, container e volumi. Abbassarne la dimensione massima fa la stessa cosa. Docker dice che l'immagine corrente viene eliminata e tutto ciò che contiene va con essa.

Per vedere cosa è davvero recuperabile, chiedilo a Docker, da una normale finestra Terminale:

```
docker system df
```

`docker system prune` rimuove container fermati, reti inutilizzate, immagini pendenti e cache di build. Chiede prima. Non rimuove i volumi a meno che tu non aggiunga un flag che questo articolo non aggiungerà, perché i volumi contengono database e altri dati che intendevi conservare. Chiudere Docker quando hai finito è la questione di velocità, trattata in [Perché il mio Mac è lento?](/it/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Su quale numero agire

| Cosa stai guardando | Cosa include | Cosa puoi fare oggi |
| --- | --- | --- |
| Archiviazione, dopo una pulizia che ha usato il Cestino | File ancora seduti nel Cestino | Apri il Cestino, controllalo, svuotalo |
| Spazio disponibile, maggiore dello spazio libero | Spazio libero più cache eliminabili e snapshot locali | Lascia che macOS rilasci quello spazio quando qualcosa ne ha bisogno |
| Un file enorme nel Finder, un'immagine disco Docker | La dimensione massima dell'immagine, che può essere molto sopra i byte usati | Leggi la dimensione effettiva nelle impostazioni di Docker. Fai prune dentro Docker |

Se il disco di avvio è davvero pieno e il Mac è lento per questo, è un problema diverso da un numero che sembra solo pieno. I controlli per un Mac lento sono nell'articolo collegato sopra.

## Fonti

- Apple, [Liberare spazio di archiviazione su Mac](https://support.apple.com/en-us/102624). Aggiornato il 16 ottobre 2026. Il Cestino trattiene i byte finché non lo svuoti.
- Apple, [Trovare ed eliminare file sul tuo Mac](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Spazio libero e spazio disponibile.
- Apple, [Informazioni sugli snapshot locali di Time Machine](https://support.apple.com/en-us/102154). Aggiornato il 6 luglio 2026. Quanto durano gli snapshot e come Apple dice di eliminarli.
- Apple, [Visualizzare gli snapshot APFS in Utility Disco](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Documentazione Docker, [FAQ per Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Dimensione massima rispetto allo spazio consumato e cosa elimina l'abbassamento del limite.
