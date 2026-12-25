---
title: "Posso eliminare DeviceSupport iOS di Xcode? Cosa contiene e cosa ritorna"
description: Sì. Le cartelle DeviceSupport sono copie di simboli da dispositivi che hai collegato. Xcode li copia di nuovo, lentamente, alla prossima connessione di quella versione del sistema.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Sì. Contiene file di simboli per dispositivi che hai collegato, non i tuoi progetti o i tuoi archivi.
comesBack: Sì, copiati di nuovo dal dispositivo alla prossima connessione di uno con quella versione del sistema. La prima connessione successiva è più lenta.
lightmac: La Pulizia con un clic conserva la versione del sistema più recente per piattaforma e prende quelle più vecchie dopo 60 giorni di inutilizzo.
---

Sì, puoi eliminare `~/Library/Developer/Xcode/iOS DeviceSupport`. È una cache di simboli di debug per i sistemi operativi dei dispositivi che hai collegato a Xcode. Nulla di tuo è dentro. Se colleghi di nuovo un dispositivo con quella versione del sistema, i simboli vengono copiati di nuovo e quella prima connessione è lenta.

Apple non documenta questa cartella, quindi questa pagina dice solo a cosa serve la cartella e cosa ha osservato LightMac. Non promette dettagli interni.

## Cosa c'è in DeviceSupport iOS?

Una cartella per versione del sistema di un dispositivo che hai collegato, più cartelle sorelle per le altre piattaforme. Ciascuna contiene simboli per quel sistema, che Xcode usa quando fai debug di un'app sul dispositivo. La tua app chiama codice di sistema che non è nel tuo progetto e quei simboli lo descrivono.

| Cartella | Piattaforma |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone e iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | Altri Mac su cui fai debug |

Non vedrai tutte e quattro su ogni Mac. Una cartella esiste solo per una piattaforma da cui hai collegato un dispositivo. Su uno dei nostri Mac nessuna esisteva affatto, perché nessun dispositivo fisico era stato collegato.

## È sicuro eliminare DeviceSupport?

Sì. Questi file sono copie e il dispositivo è l'originale. Se una versione del sistema è vecchia e non hai un dispositivo che la esegue, potresti non aver mai più bisogno della cartella. Se ti serve, Xcode la recupera di nuovo. Il costo usuale è un'attesa mentre Xcode prepara il dispositivo per il debug.

Chiudi Xcode prima di svuotare la cartella a mano. Questo evita che Xcode scriva in una cartella che stai rimuovendo.

## Quanto spazio posso recuperare?

Contiene una cartella per ciascuna versione del sistema che hai collegato, quindi un telefono aggiornato attraverso più rilasci può lasciarne diverse. Controlla quanto è grande la tua prima di decidere:

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

Quel comando legge soltanto. Le cartelle per versioni per cui non hai più un dispositivo sono quelle che vale la pena rimuovere. La versione più recente è quella che più probabilmente ti servirà alla prossima connessione.

## Cosa fa LightMac con DeviceSupport

LightMac conserva la versione del sistema più recente in ciascuna cartella di piattaforma e la lascia stare. Le versioni più vecchie vanno nella Pulizia con un clic una volta inutilizzate da 60 giorni. Le loro cache dei simboli vanno dopo 3 giorni. Tutto ciò che viene rimosso va nel Cestino e Annulla lo rimette al suo posto.

Quella regola conserva la cartella che probabilmente userai e svuota quelle che hai superato. L'elenco di cosa può prendere Pulizia è in [Cosa pulisce LightMac](/it/safety/).

## DeviceSupport è uguale ai simulatori o agli archivi?

No. DeviceSupport è per dispositivi fisici. [I simulatori](/it/folders/xcode-simulators/) sono una cartella separata e un dispositivo simulatore contiene app e dati che non ritornano. [Gli archivi](/it/folders/xcode-archives/) sono build che hai distribuito e Apple ti dice di conservarli. Dei tre, DeviceSupport è quello che ritorna da solo.

Quanto tempo impiega ciascuna cartella da sviluppatore a ritornare è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Apple, [Compilare la tua app per includere le informazioni di debug](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Cosa sono i simboli di debug e perché il debug ne ha bisogno.
- Apple, [Gestire i tuoi dispositivi simulati e fisici in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Abbinare dispositivi fisici a Xcode.
- Apple non pubblica alcuna pagina per le cartelle DeviceSupport stesse. I nomi delle cartelle e le sorelle per piattaforma provengono dal controllo dei nostri Mac e dalle regole di LightMac.
