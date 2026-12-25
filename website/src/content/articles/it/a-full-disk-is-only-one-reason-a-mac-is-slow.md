---
title: Perché il mio Mac è lento? Un disco pieno è solo una delle cause
description: Un Mac lento ha un elenco di cause, e un pulitore non è fra queste. Come distinguere un disco pieno dalla pressione di memoria, dagli elementi di login, da Spotlight e da una macchina virtuale.
date: 2026-12-10
updated: 2026-12-11
---

Apple indica cinque motivi per cui un Mac funziona lentamente. Un pulitore non è tra questi. Troppo poco spazio sul disco di avvio, un'app che richiede più memoria, un'app che non è adatta a questo Mac, app lasciate aperte o un problema con il disco. Svuotare una cache restituisce spazio su disco. L'app ricostruisce la cache alla prossima apertura.

## Quale controllo corrisponde al rallentamento

Fai una cosa ripetibile: apri lo stesso progetto, passa alle stesse app, carica lo stesso file. Poi fai corrispondere ciò che vedi.

| Cosa noti | Dove guardare | Cosa dice Apple di fare |
| --- | --- | --- |
| Lo spazio di archiviazione è quasi pieno e salvataggio o installazione si bloccano | Impostazioni di Sistema, Generali, Archiviazione | Sposta i file su un altro disco o elimina i file che non ti servono più |
| Passare da un'app all'altra scatta e il grafico Memoria è giallo o rosso | Monitoraggio attività, Memoria | Chiudi un'app che non stai usando. Il rosso significa che al Mac serve più RAM |
| Il primo minuto dopo l'accesso è la parte lenta | Elementi di login ed estensioni | Disattiva gli elementi che non desideri. Tieni premuto Maiusc una volta per accedere senza di essi |
| Spotlight dice Indicizzazione e ventole o disco restano occupati | La finestra Spotlight (Command-Space) | Lasciala fare. Su un disco grande può richiedere ore o giorni |
| Un programma è occupato e Docker o un'altra macchina virtuale è aperta | Monitoraggio attività, CPU | Chiudi quel programma quando hai finito di usarlo |

Le righe qui sotto sono quei controlli, con la parte che un pulitore non può vedere.

## Un disco pieno rallenta un Mac?

Sì, quando il disco di avvio è quasi pieno. [Apple mette il disco di avvio per primo.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) Se non ha abbastanza spazio libero, sposta i file altrove ed elimina ciò che non ti serve più. Le impostazioni di archiviazione possono anche offrire di conservare i file in iCloud e indicare i file di grandi dimensioni. Apple non pubblica una percentuale che conti come "abbastanza". Un disco da 256 GB e un disco da 2 TB non sono lo stesso problema alla stessa percentuale di occupazione.

Questo è l'unico punto in cui spazio e velocità si incontrano. [Lo swap è spazio sul disco di avvio](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) usato per spostare dati fuori dalla RAM e riportarli indietro. Un Mac con poca memoria e poco spazio su disco non ha dove mettere quei dati. Fare spazio allora velocizza davvero la macchina, perché il vincolo era il disco.

Svuota il Cestino se conti su quei byte. Finché non lo fai, [sono ancora occupati.](https://support.apple.com/en-us/102624) Cosa non eliminare mentre fai spazio è in [Cosa un pulitore per Mac non deve mai eliminare](/it/articles/what-a-mac-cleaner-must-never-delete/).

## Liberare RAM rende un Mac più veloce?

No. Apple dice che la memoria libera, da sola, non rende un Mac più veloce. Apri Monitoraggio attività, fai clic su Memoria e leggi il grafico in basso prima di qualsiasi altro dato. [La lettura di Apple:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Verde: il Mac sta usando la sua RAM in modo efficiente.
- Giallo: potrebbe alla fine richiedere più RAM.
- Rosso: richiede più RAM.

La stessa guida dice che la memoria libera o inutilizzata non rende, da sola, il computer più veloce. macOS ottiene le sue prestazioni usando la memoria che ha. I file in cache sono file conservati in memoria altrimenti inutilizzata, così riaprire un'app è più rapido. Restano finché qualcosa non li sovrascrive.

Un'utilità che "libera RAM" sta buttando via quei file in cache. Il numero sale. Il prossimo avvio paga il costo che Apple cercava di evitare. Chiudi l'app che è davvero grande. Se la pressione resta rossa per il lavoro che fai ogni giorno, al Mac serve più memoria o meno lavoro contemporaneamente. Su Apple silicon in genere non puoi aggiungere RAM in seguito. La pagina di Apple dice di tenere premuto Option, aprire Informazioni di sistema, fare clic su Memoria e leggere Memoria aggiornabile.

La schermata Il mio Mac di LightMac usa lo stesso segnale del kernel, in tre parole. Normale: ampio margine per le app che hai aperte. Occupata: macOS sta comprimendo la memoria per tenere il passo e per ora non c'è nulla da fare. Tesa: le app possono rallentare e chiuderne alcune aiuta. Non svuota la memoria per te.

## Perché il mio Mac è lento subito dopo l'accesso?

Un Mac lento per il primo minuto e poi a posto sta spesso ancora aprendo ciò che gli hai chiesto di aprire. Gli elementi di login sono app, documenti, cartelle e server. L'attività in background delle app è l'elenco delle app autorizzate a lavorare mentre non sono aperte: verificare gli aggiornamenti, sincronizzare.

Entrambi gli elenchi si trovano in Impostazioni di Sistema, Generali, [Elementi di login ed estensioni.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Rimuovi un elemento di login selezionandolo e facendo clic sul pulsante di rimozione. Per provare un accesso senza nessuno di essi, [tieni premuto Maiusc](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) mentre fai clic su Accedi, oppure tieni premuto Maiusc durante la barra di avanzamento all'avvio se non vedi mai la finestra di accesso. Rilascia Maiusc quando appare il desktop. Quel salto vale per un accesso. Non cambia l'elenco. Launch agent, daemon e residui di app eliminate sono un elenco separato, in [Cosa si avvia con il tuo Mac oltre ad Apple](/it/articles/what-starts-with-your-mac-besides-apple/).

LightMac può mostrare cosa si avvia con il Mac, compresi i residui di app che hai già rimosso. L'elenco è di sola lettura. Disattivare un elemento resta compito di quella schermata delle Impostazioni di Sistema.

## L'indicizzazione di Spotlight sta rallentando il mio Mac?

Spotlight crea un indice privato sul Mac. [La pagina di Apple](https://support.apple.com/en-us/102321), aggiornata il 25 agosto 2026, dice che l'indicizzazione avviene quando configuri il Mac per la prima volta, dopo un aggiornamento del software e quando i dati cambiano: una nuova app, nuova posta, nuovi messaggi. Con molti dati può richiedere ore o giorni. Gli aggiornamenti successivi sono più rapidi. Finisce prima quando non stai usando il Mac, è alimentato e connesso a Wi-Fi o Ethernet.

Mentre questo sta accadendo, premi Command-Space. Una riga di indicizzazione in cima alla finestra Spotlight significa che questo è il lavoro in corso. Lasciala fare.

Una cartella che cambia tutto il giorno mantiene l'indice in aggiornamento, perché Apple dice che l'indice si aggiorna quando i dati cambiano. L'output di build e le cartelle delle dipendenze sono quel tipo di cartella. Cosa ritorna e cosa no è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/). Il rallentamento appartiene al lavoro che li riscrive, non a una cache che puoi buttare via.

I primi minuti dopo l'accesso sono facili da interpretare male. Howard Oakley ha registrato i processi di Spotlight per circa 11 minuti dopo l'accesso su un Mac mini M4 Pro con macOS 26.2, il 10 febbraio 2026, e ha trovato la fase più intensa soprattutto sui core a efficienza, con le scansioni quotidiane di XProtect e un backup iniziale di Time Machine nella stessa finestra. [Le sue note sono qui.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) Un picco di `mdworker` subito dopo l'accesso non è, da solo, un indice guasto.

## Docker rallenta un Mac?

Può farlo, mentre la sua macchina virtuale è in esecuzione. Docker Desktop su un Mac esegue i container all'interno di una macchina virtuale Linux. [Le sue impostazioni](https://docs.docker.com/desktop/settings-and-maintenance/settings/) assegnano per impostazione predefinita metà della memoria del Mac a quella VM. Monitoraggio attività mostra allora un processo per l'intero guest. Non vedi il database al suo interno come riga propria.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) è attivo per impostazione predefinita. Dopo che nessun container è stato eseguito per un periodo (5 minuti, a meno che tu non lo abbia cambiato), Docker ferma la VM. Docker dice che questo riduce l'uso di CPU e memoria dell'host di 2 GB o più. Un'icona a forma di luna sull'icona di stato di Docker significa che la VM è ferma. I comandi che avviano un container la risvegliano, e il primo richiede circa da 3 a 10 secondi.

Se Resource Saver è disattivato, o un container è ancora in esecuzione, la VM resta attiva e il Mac spende quella memoria che tu guardi Docker o no. Chiudi Docker Desktop quando hai finito il lavoro. Questa è la correzione per la velocità. Eliminare l'immagine disco di Docker è un atto diverso e distruttivo: [le FAQ Mac di Docker](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) dicono che abbassare la dimensione massima dell'immagine disco elimina l'immagine e, con essa, ogni container e immagine. Anche altri strumenti riportano la dimensione massima di quel file, non lo spazio che sta usando. Come quei numeri di archiviazione si separano è in [Perché l'archiviazione del Mac resta piena anche dopo aver eliminato file](/it/articles/why-mac-storage-numbers-disagree/).

## Pulire un Mac lo rende più veloce?

Solo quando il disco era troppo pieno. Una pulizia restituisce spazio su disco, quando i file erano cache reali, vecchi log o programmi di installazione che puoi scaricare di nuovo. Restituisce velocità solo nel caso qui sopra, in cui il disco di avvio era troppo pieno per funzionare. Un Mac con disco mezzo vuoto e un grafico Memoria rosso non diventa più veloce perché un pulitore ha eliminato `~/Library/Caches`. Ottiene un prossimo avvio più lento delle app le cui cache hai rimosso.

Trova quale riga della tabella corrisponde al Mac davanti a te. Cambia quell'unica cosa. Ripeti la stessa attività. Se nulla è cambiato, quella riga era la causa sbagliata.

## Fonti

- Apple, [Se il tuo Mac funziona lentamente](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [Visualizzare l'uso della memoria in Monitoraggio attività](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). Swap, file in cache e il grafico Pressione della memoria.
- Apple, [Verificare se il tuo Mac richiede più RAM](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Verde, giallo e rosso, e la nota che la memoria libera da sola non significa un Mac più veloce.
- Apple, [Liberare spazio di archiviazione su Mac](https://support.apple.com/en-us/102624). Aggiornato il 16 ottobre 2026.
- Apple, [Elementi di login ed estensioni](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Aprire automaticamente gli elementi all'accesso](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Il salto con il tasto Maiusc.
- Apple, [Informazioni sull'indicizzazione Spotlight](https://support.apple.com/en-us/102321). Aggiornato il 25 agosto 2026.
- Howard Oakley, [In the background: Spotlight indexing](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10 febbraio 2026.
- Documentazione Docker, [Modificare le impostazioni di Docker Desktop](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Il limite di memoria predefinito è metà della memoria dell'host.
- Documentazione Docker, [Modalità Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Documentazione Docker, [FAQ per Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). L'immagine disco e cosa elimina l'abbassamento della sua dimensione massima.
