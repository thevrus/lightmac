---
title: Cosa sono i Dati di sistema sul tuo Mac e come ridurli
description: I Dati di sistema sono la riga residua su un Mac, non una cartella che puoi svuotare. Ecco la mappa di cosa contiene davvero e quale parte puoi toccare.
date: 2026-12-10
updated: 2026-12-11
---

I Dati di sistema sono la riga residua e li riduci una cartella alla volta. [Apple dice che non puoi gestire quella categoria come categoria.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Contiene log, cache, file di memoria virtuale, font, plug-in e supporto delle app. La dimensione cambia con lo stato del Mac. Ti occupi delle cartelle reali al suo interno. Un pulitore che seleziona l'intera riga in una volta non sa quale file intende.

## Cosa sono i Dati di sistema su un Mac?

[L'articolo Apple sull'archiviazione](https://support.apple.com/en-us/102624) chiama Dati di sistema, talvolta etichettati Altro, lo spazio usato da file Apple e di terze parti che non rientrano in Applicazioni, Documenti, Foto o nelle altre righe nominate. La categoria è una misurazione. Non è una cartella nel Finder con quel nome.

La schermata Il mio Mac di LightMac, Cosa sono i Dati di sistema?, misura le cartelle qui sotto su questo Mac. Non rimuove nulla. La pulizia con un clic prende ancora solo elementi junk, cold e idle, ciascuno con un percorso.

| Cosa è finito nella riga | Chi dovrebbe toccarlo | Dove sono i dettagli |
| --- | --- | --- |
| Cache e log | Tu, dopo aver saputo che l'app li ricostruisce | Qui sotto e la pagina per sviluppatori sulle cartelle di build |
| Il Cestino, lo spazio eliminabile, gli snapshot locali | Soprattutto macOS. Svuoti tu il Cestino | [Perché l'archiviazione del Mac resta piena anche dopo aver eliminato file](/it/articles/why-mac-storage-numbers-disagree/) |
| Backup di iPhone e iPad | Tu, dall'elenco dei backup del Finder, non per nome di cartella | Qui sotto |
| Docker, Xcode, simulatori, cartelle dei pacchetti | Tu, sapendo cosa ritorna | [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/) |
| File di supporto di app che hai già rimosso | Tu, abbinati per id del bundle | [Cosa resta dopo aver eliminato un'app per Mac](/it/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, swap, cartelle home di altri utenti | Lasciali stare | Qui sotto |

## È sicuro eliminare cache e log?

Sì per `~/Library/Caches` e `~/Library/Logs`. No per Application Support. `~/Library/Caches` e `~/Library/Logs` sono il contenuto ordinario di questa riga. Un'app dovrebbe sopravvivere a perdere una cache. Il prossimo avvio è più lento mentre la ricostruisce. Quello scambio è spazio su disco per un'attesa e non rende il Mac più veloce. Quando un Mac lento e un disco pieno sono problemi diversi è in [Perché il mio Mac è lento?](/it/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support è archiviato nella stessa riga vaga e non è una cache. Un database lì dentro può essere l'unica copia della tua posta, delle tue chat o di una libreria. Quelli restano. L'elenco è in [Cosa un pulitore per Mac non deve mai eliminare](/it/articles/what-a-mac-cleaner-must-never-delete/).

## Snapshot, il Cestino e spazio che è sia libero sia usato

Tre cose gonfiano questa riga senza essere un mucchio di junk che puoi trascinare fuori.

I file nel Cestino contano ancora finché non lo svuoti. Gli snapshot locali di Time Machine sono conteggiati come archiviazione disponibile e Apple li elimina quando invecchiano o quando qualcosa richiede lo spazio. Lo spazio eliminabile può apparire sia come usato sia come disponibile. Gli stessi byte, due risposte.

Nulla di ciò viene risolto eliminando una cartella chiamata Dati di sistema, perché non ne esiste una. I numeri separati e il modo di Apple di eliminare gli snapshot locali sono in [Perché l'archiviazione del Mac resta piena anche dopo aver eliminato file](/it/articles/why-mac-storage-numbers-disagree/).

## Come elimino vecchi backup di iPhone su un Mac?

Il Finder conserva i backup in `~/Library/Application Support/MobileSync/Backup/`. [La pagina di Apple](https://support.apple.com/en-us/108809), aggiornata il 20 ottobre 2026, ti dice di aprire quella cartella da Vai > Vai alla cartella. Ogni backup è una directory chiamata con un lungo identificatore, non con il nome del telefono. Per questo non ne scegli uno nel Finder e lo butti via.

Collega il dispositivo, selezionalo nella barra laterale del Finder, apri Generali e fai clic su Gestisci backup. L'elenco mostra il dispositivo e la data. Elimina, o archivia se vuoi evitare che quel backup venga sostituito. Apple dice che un backup eliminato non può essere recuperato. Eliminarlo non rimuove nulla dal telefono stesso.

Un backup di un telefono che non hai più e i cui dati vivono sul telefono che usi ora è quello che sta usando questa riga per nulla. Il backup più recente di un telefono che usi ancora è quello da conservare, a meno che iCloud non abbia già una copia aggiornata.

## Docker, Xcode e le app che hai rimosso

DerivedData, simboli dei dispositivi, runtime dei simulatori, `node_modules` e l'immagine disco di Docker sono abbastanza grandi da dominare i Dati di sistema su un Mac da sviluppatore. Non sono un solo tipo di file. Alcuni si ricostruiscono alla prossima compilazione. Archivi, volumi Docker e un progetto senza lockfile no. Quella divisione è [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

File di supporto, helper di login e un record Homebrew possono trovarsi qui dopo che l'app stessa è nel Cestino. Abbinali per id del bundle e lascia una cartella che un'altra app installata usa ancora. Quel controllo è [Cosa resta dopo aver eliminato un'app per Mac](/it/articles/what-remains-after-you-delete-a-mac-app/).

## Cosa lasci stare

`/System` è macOS. Swap e immagine di sospensione sono i file di memoria virtuale che Apple include in questa categoria. Esistono perché il Mac è in esecuzione. Rimuoverli non è una pulizia e un pulitore che li offre mira alla cosa sbagliata.

Le cartelle home di altri utenti sono i loro file. I font che hai installato di proposito sono tuoi. Un plug-in che un'app che usi ancora carica all'avvio appartiene a quell'app, anche se la barra di archiviazione lo ha archiviato sotto Dati di sistema.

## Perché i Dati di sistema sono cresciuti dopo un aggiornamento macOS?

Le persone segnalano Dati di sistema che saltano subito dopo un aggiornamento, in thread della Community Apple come [700 GB dopo l'aggiornamento Tahoe 26.2](https://discussions.apple.com/thread/256239409) e [150 GB](https://discussions.apple.com/thread/256265577). Due cose che Apple documenta accadono in quel momento. Time Machine [fa uno snapshot locale prima di un aggiornamento macOS](https://support.apple.com/en-us/102154) e resta sul disco finché Time Machine non lo rimuove. Spotlight [reindicizza dopo un aggiornamento del software](https://support.apple.com/en-us/102321), il che con molti dati può richiedere ore o giorni. Apple non dice che nessuna delle due spieghi un salto di quella dimensione.

Dai al Mac un giorno alimentato e rileggi la barra. Se è ancora grande, `tmutil listlocalsnapshots /` mostra se gli snapshot ci sono. Legge soltanto. I passaggi Apple per eliminarli sono in [Perché l'archiviazione del Mac resta piena anche dopo aver eliminato file](/it/articles/why-mac-storage-numbers-disagree/).

## Perché il numero cambia quando non hai eliminato nulla

Apple dice che la categoria varia con lo stato corrente del Mac. Un riavvio elimina i file temporanei. [L'avvio in modalità sicura](https://support.apple.com/en-us/102624) svuota alcune cache di sistema, che vengono ricreate man mano che lavori. Gli snapshot invecchiano da soli. La barra può ridursi senza alcun pulitore coinvolto e può ricrescere lo stesso giorno perché un'app ha ricostruito una cache o Time Machine ha fatto un altro snapshot.

Se il numero è grande, apri la riga corrispondente alla tabella. Cambia quell'unica cosa. Rileggi la barra dopo che ha avuto tempo di ricontarla. Il riconteggio non è istantaneo e un secondo passaggio su "Dati di sistema" come pulsante unico non lo renderà tale.

## Fonti

- Apple, [Modificare le impostazioni di Archiviazione su Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). I Dati di sistema non possono essere gestiti come categoria. Includono log, cache, file VM, font, supporto delle app e plug-in e cambiano con lo stato del Mac.
- Apple, [Liberare spazio di archiviazione su Mac](https://support.apple.com/en-us/102624). Aggiornato il 16 ottobre 2026. I Dati di sistema (o Altro) sono tutto ciò che non appartiene a una categoria più specifica. La modalità sicura svuota alcune cache di sistema.
- Apple, [Informazioni sugli snapshot locali di Time Machine](https://support.apple.com/en-us/102154). Aggiornato il 6 luglio 2026. Uno snapshot viene fatto prima di un aggiornamento macOS.
- Apple, [Informazioni sull'indicizzazione Spotlight](https://support.apple.com/en-us/102321). Aggiornato il 25 agosto 2026. L'indicizzazione si ripete dopo un aggiornamento del software.
- Apple Community, [Dati di sistema 700GB dopo l'aggiornamento Tahoe 26.2](https://discussions.apple.com/thread/256239409) e [Come risolvere i Dati di sistema che occupano 150GB?](https://discussions.apple.com/thread/256265577). Segnalazioni singole, non un sondaggio.
- Apple, [Individuare e gestire i backup di iPhone, iPad e iPod touch](https://support.apple.com/en-us/108809). Aggiornato il 20 ottobre 2026. Il percorso MobileSync e l'eliminazione di un backup dal Finder. Un backup eliminato non può essere recuperato.
