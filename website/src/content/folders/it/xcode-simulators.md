---
title: "Posso eliminare i simulatori Xcode? Dispositivi vs runtime, in sicurezza"
description: Sì, ma due cose diverse si nascondono sotto un nome. I dispositivi contengono le tue app di test e i tuoi dati. I runtime sono le grandi immagini del sistema e Xcode può scaricarle di nuovo.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: Soprattutto. Un runtime è un download che puoi recuperare di nuovo. Un dispositivo contiene app e dati che vi hai messo e quelli non ritornano.
comesBack: Un runtime viene scaricato di nuovo da Xcode. Un dispositivo eliminato può essere rifatto, vuoto. Le sue app e i suoi dati sono spariti.
lightmac: La Pulizia con un clic prende solo un simulatore il cui runtime è stato rimosso, poiché non può più avviarsi. Ogni altro simulatore aspetta te.
measured: 23 GB in CoreSimulator/Devices su 6 simulatori in 2 runtime (iOS 26.5 e iOS 27.0); il simulatore più grande è 6.07 GB e il più piccolo 2.35 GB, su Xcode 27.3 (dicembre 2026)
---

Sì, puoi eliminare i simulatori, ma "simulatore" significa due cose e si comportano diversamente. Un runtime è l'immagine del sistema operativo e Xcode la scarica di nuovo ogni volta che glielo chiedi. Un dispositivo è un telefono simulato con app e dati propri. Eliminare un dispositivo è più vicino a cancellare un telefono che a svuotare una cache.

## Qual è la differenza tra un dispositivo simulatore e un runtime?

Un runtime è il sistema stesso di iOS (o watchOS, tvOS, visionOS). Un dispositivo è un modello, come un iPhone, configurato per girare su un runtime.

| | Dispositivo | Runtime |
| --- | --- | --- |
| Cos'è | Un telefono simulato, con le sue app, impostazioni e file | L'immagine del sistema da cui il dispositivo si avvia |
| Dove | `~/Library/Developer/CoreSimulator/Devices`, una cartella per dispositivo | Gestito da Xcode, non dentro quella cartella |
| Perso se eliminato | Le tue app di test e i loro dati | Nulla nel runtime. I dispositivi su cui è costruito smettono di avviarsi finché non lo reinstalli e Pulizia di LightMac allora li prende |
| Rimuovi con | Device Hub, o `simctl delete` | Xcode > Impostazioni > Componenti, o `simctl runtime delete` |

Su uno dei nostri Mac la cartella Devices era di 23 GB su 6 simulatori in 2 runtime. Il simulatore più grande era 6.07 GB e il più piccolo 2.35 GB. `xcrun simctl runtime list` mostrava i due runtime come immagini disco separate, quindi quei 23 GB non li includevano.

## Come elimino i runtime inutilizzati?

In Xcode, scegli Xcode > Impostazioni e fai clic su Componenti. La [documentazione Apple](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) dice che Xcode mostra ciascun componente installato con l'archiviazione che puoi recuperare. Sotto Altre piattaforme installate, fai clic sul pulsante informazioni accanto a un runtime e fai clic su Elimina. Per recuperarne uno, usa il pulsante Ottieni o Aggiungi piattaforme per un rilascio più vecchio.

Dal Terminale, elenca prima. Elencare legge soltanto:

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` mostra le opzioni di eliminazione: un runtime specifico, `--notUsedSinceDays <days>`, `--unusable` o `--outdated`. Ha anche `--dry-run`, che stampa cosa verrebbe eliminato e non elimina nulla. Eseguilo prima.

## Cosa fa simctl delete unavailable?

Elimina i dispositivi simulatore che l'Xcode corrente non può eseguire. `xcrun simctl help delete` lo descrive come l'eliminazione di "dispositivi non supportati dall'SDK Xcode corrente". Dopo aver rimosso un runtime, i dispositivi costruiti su di esso restano indietro senza modo di avviarsi e questo comando li svuota.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

Il primo comando mostra quali dispositivi sono contrassegnati come non disponibili. Lo stesso testo di aiuto elenca altre due forme. `unused-default` rimuove i dispositivi predefiniti mai usati e `all` rimuove ogni dispositivo. Un dispositivo eliminato così è sparito. Le sue app e i suoi dati non ritornano.

## È sicuro eliminare un dispositivo simulatore?

È sicuro per il tuo Mac e per il tuo codice sorgente. Nulla in un dispositivo è sorgente. Ciò che perdi è ciò che vi hai configurato: un account di test con accesso effettuato, un database riempito a mano, uno stato di app predisposto. Se lo ricostruisci da uno script, eliminare non costa nulla. Se non lo fai, conserva il dispositivo.

Puoi sempre crearne uno nuovo. Device Hub, che Apple documenta sotto [Gestire i tuoi dispositivi simulati e fisici](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub), crea un simulatore per qualsiasi runtime installato, o `xcrun simctl create <name> <device type> [<runtime>]` fa lo stesso. Il nuovo dispositivo parte vuoto.

Non trascinare la cartella CoreSimulator nel Cestino a mano. Xcode e `simctl` conservano un elenco di dispositivi e una cartella rimossa alle loro spalle lascia voci che puntano a nulla.

## Cosa fa LightMac con i simulatori

LightMac tratta un dispositivo simulatore come cold e la sua Pulizia con un clic ne prende uno solo quando il suo runtime è stato rimosso, quindi non può più avviarsi. Ogni altro dispositivo aspetta che tu scelga, perché potrebbe contenere app e dati che desideri. Un dispositivo che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto.

I file simulatore più piccoli sono semplice cache. La cartella `data/tmp` di ciascun dispositivo e `~/Library/Logs/CoreSimulator` sono junk. `CoreSimulator/Caches`, i simulatori playground in `~/Library/Developer/XCPGDevices` e i simulatori di anteprima SwiftUI in `~/Library/Developer/Xcode/UserData/Previews` sono cache che Pulizia nell'app prende, anche usate di recente. Il comando `clm` aspetta che siano inutilizzate da 3 giorni. Un simulatore di quel runtime ricostruisce la sua cache alla prossima volta che si avvia. L'elenco completo è in [Cosa pulisce LightMac](/it/safety/).

Le cartelle Xcode vicine seguono regole diverse. [DerivedData](/it/folders/xcode-deriveddata/) è output di build che ritorna alla prossima build e [il supporto dispositivi](/it/folders/xcode-device-support/) ritorna quando un dispositivo con quella versione del sistema si collega. Per quanto aspetta ciascuno, vedi [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Apple, [Scaricare e installare componenti Xcode aggiuntivi](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Impostazioni dei componenti, cifra di archiviazione recuperabile ed eliminazione di un runtime.
- Apple, [Gestire i tuoi dispositivi simulati e fisici in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Aggiungere e rimuovere simulatori.
- `xcrun simctl help delete`, `xcrun simctl runtime help` e `xcrun simctl help create`, eseguiti con Xcode 27.3 su macOS. Le opzioni delete e runtime citate sopra.
