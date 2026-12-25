---
title: "Posso eliminare gli archivi Xcode? Perché Apple dice di conservare le build distribuite"
description: Solo se la build non è su App Store o TestFlight. Apple dice di conservare l'archivio di ogni build che distribuisci, perché i rapporti sugli arresti anomali ne richiedono il dSYM.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Solo per build che non hai mai distribuito. Apple dice di conservare l'archivio di ogni build che distribuisci.
comesBack: No. Un archivio è una build che hai fatto una volta. Ricostruire lo stesso sorgente in seguito non dà lo stesso dSYM.
lightmac: Solo revisione, mai con un clic. LightMac elenca gli archivi e anche i file .xcarchive dentro i progetti, affinché tu decida.
---

Solo se non hai mai distribuito quella build. `~/Library/Developer/Xcode/Archives` contiene gli archivi che hai fatto con Prodotto > Archivia e l'istruzione di Apple nella documentazione Xcode è netta: "Devi conservare l'archivio Xcode per ciascuna build della tua app che distribuisci." A differenza della maggior parte delle cartelle da sviluppatore, nulla ricrea un archivio.

## Cosa c'è in un archivio Xcode?

Un archivio è una build della tua app con le sue informazioni di debug, conservata come bundle `.xcarchive`. [Creare un archivio della tua app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app) di Apple dice che quando distribuisci, Xcode reimpacchetta il contenuto dell'archivio per il metodo che scegli. Quando archivi, [Xcode raccoglie tutti i binari e i file `dSYM`](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) per la tua app e li conserva dentro di esso.

Li vedi nell'organizzatore Archivi: Finestra > Organizzatore, scegli la tua app e fai clic su Archivi sotto Prodotti. I file si trovano sotto il percorso sopra, quindi li mostra anche il Finder.

## Perché Apple dice di conservare gli archivi?

Per i rapporti sugli arresti anomali. Un binario e il suo file `dSYM` sono legati da un UUID di build e i due sono compatibili solo quando gli UUID sono identici. Ricostruisci lo stesso sorgente con una versione Xcode o impostazioni di build diverse e gli UUID non corrispondono. La pagina Apple dice di conservare "i file `dSYM` per le build specifiche che distribuisci".

Senza il dSYM corrispondente, un rapporto sugli arresti anomali è un elenco di indirizzi esadecimali. Xcode aggiunge i nomi dei simboli ai rapporti sugli arresti anomali quando i file `dSYM` corretti sono sul Mac. Apple dice anche che senza l'archivio, "potresti non essere in grado di diagnosticare un problema dai rapporti sugli arresti anomali."

## Quali archivi sono sicuri da eliminare?

| Archivio | Sicuro da eliminare? |
| --- | --- |
| Una build che non hai mai caricato o esportato | Di solito sì |
| Una build in TestFlight o su App Store | Conservala, a meno che tu non abbia salvato i suoi dSYM altrove |
| L'ultima build di ciascuna versione distribuita | Conservala |
| Una build da una versione che nessuno può più eseguire | Scelta tua |

Se hai caricato simboli con una build, App Store Connect può aggiungere i nomi dei simboli ai rapporti sugli arresti anomali che consegna all'organizzatore degli arresti anomali. Puoi anche selezionare un archivio nell'organizzatore Archivi e scaricarvi i simboli di debug, secondo [l'aiuto Xcode di Apple](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), il che aiuta se all'archivio che conservi ancora mancano.

Controlla un dSYM contro un binario prima di buttare l'archivio:

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

UUID corrispondenti significano che la coppia appartiene insieme.

## Eliminare un archivio libera molto spazio?

Dipende dall'app. Ogni archivio porta una build completa e i suoi simboli, quindi la cartella cresce con ogni versione che distribuisci. Controllala prima di decidere, poiché il comando legge soltanto:

```
du -sh ~/Library/Developer/Xcode/Archives
```

Non avevamo una cartella Archivi sul Mac che abbiamo misurato, quindi questa pagina non dà una dimensione.

## Cosa fa LightMac con gli archivi

LightMac non prende mai un archivio con un clic. Gli archivi sono nel livello di revisione: elencati così puoi vederli e rimossi solo quando scegli. Questo copre `~/Library/Developer/Xcode/Archives` e qualsiasi `.xcarchive` dentro un progetto. Tutto ciò che rimuovi va nel Cestino e Annulla lo rimette al suo posto, ma un archivio che hai svuotato dal Cestino non ritornerà. Cosa può prendere Pulizia è elencato in [Cosa pulisce LightMac](/it/safety/).

Altre cartelle Xcode sono più sicure da svuotare. [DerivedData](/it/folders/xcode-deriveddata/) viene ricostruita alla prossima compilazione e [il supporto dispositivi](/it/folders/xcode-device-support/) viene copiato di nuovo quando un dispositivo si collega. Quanto aspetta ciascuno: [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Apple, [Compilare la tua app per includere le informazioni di debug](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). UUID di build, conservazione dei file dSYM e l'istruzione di conservare ciascun archivio distribuito.
- Apple, [Creare un archivio della tua app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). Cos'è un archivio e l'organizzatore Archivi.
- Apple, [Diagnosticare problemi usando rapporti sugli arresti anomali e log dei dispositivi](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Conserva l'archivio prima di distribuire.
- Apple, [Scaricare i simboli di debug](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode inserisce i file dSYM nell'archivio selezionato.
