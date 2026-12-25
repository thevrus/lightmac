---
title: "Posso eliminare DerivedData di Xcode? Cosa contiene e cosa costa"
description: Sì. ~/Library/Developer/Xcode/DerivedData è output di build. Eliminarla costa una build completa e un nuovo indice per progetto e nulla di tuo è dentro.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Sì. Contiene output di build, indici e log. Il tuo sorgente, la cronologia git e gli archivi non sono dentro.
comesBack: Tutto tranne i vecchi log di build e test. La prossima build di ciascun progetto è una build completa e l'indicizzazione ricomincia da capo.
lightmac: Pulizia nell'app prende DerivedData, anche le cartelle recenti quando Xcode è chiuso. La cartella di un progetto eliminato va subito.
measured: 1.6 MB nella cartella predefinita e 1.4 GB dello stesso tipo di output dentro un pacchetto Swift (dicembre 2026)
---

Sì, puoi eliminare DerivedData di Xcode. `~/Library/Developer/Xcode/DerivedData` è dove Xcode mette ciò che compila: prodotti compilati, l'indice del codice, log di build e checkout dei pacchetti Swift. Nulla di esso è sorgente. Eliminala e la prossima build di ciascun progetto parte da zero. Questo è tutto il costo.

## Cosa c'è dentro DerivedData?

Una cartella per progetto, chiamata con il nome del progetto più un hash, come `MyApp-abcdefghijklmnop`. Dentro ciascuna:

| Cartella | Cosa contiene |
| --- | --- |
| `Build` | App compilate, framework e file oggetto intermedi |
| `Index.noindex` | L'indice dietro completamento del codice, vai alla definizione e ricerca |
| `Logs` | Log di build, test ed esecuzione, quelli nel navigatore Rapporti di Xcode |
| `SourcePackages` | Pacchetti Swift con checkout e artefatti binari scaricati |

Accanto alle cartelle dei progetti si trovano cache condivise, come `ModuleCache.noindex` e `CompilationCache.noindex`. Tutti i progetti le usano e la prossima build le riempie di nuovo.

## È sicuro eliminare DerivedData?

Sì. A parte vecchi log di build e test, nulla lì va perso: una build scrive tutto di nuovo. Chiudi Xcode prima se la svuoti nel Finder. Altrimenti Xcode potrebbe star scrivendo nella cartella che hai appena rimosso.

Xcode 27 ha aggiunto una voce di menu Elimina Derived Data, che svuota la cartella per il progetto che hai aperto. Al [laboratorio Xcode WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), il team Xcode ha dato due buoni motivi per usarla: sei senza spazio su disco o una build è bloccata. Hanno anche detto che svuotarla per risolvere un fallimento è di solito aggirare un bug e che un fallimento che continua a ritornare merita un rapporto di bug.

## Come elimino DerivedData?

Tre modi, dal più ristretto al più ampio:

1. In Xcode 27, usa Elimina Derived Data per il progetto aperto.
2. Per vedere la cartella, vai a Xcode > Impostazioni > Posizioni e fai clic sulla freccia accanto al percorso Derived Data.
3. Per svuotarla tutta, chiudi Xcode ed esegui:

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

Quel comando salta il Cestino. Trascinare la cartella nel Cestino nel Finder fa lo stesso lavoro e può essere annullato.

## Perché la mia cartella DerivedData è quasi vuota?

Su uno dei nostri Mac la cartella predefinita conteneva 1.6 MB, che erano solo due cache condivise. L'output di build era altrove. Un pacchetto Swift compilato nel Terminale ha messo 1.4 GB nella sua cartella `.build/out`, disposta come DerivedData con `Intermediates.noindex`, `Products` e `ModuleCache.noindex`. `swift build --help` nomina il motivo: il motore di build predefinito è ora Swift Build, lo stesso motore che usa Xcode, e scrive nella cartella `.build` del pacchetto. Uno script di build che passa `xcodebuild -derivedDataPath <folder>` fa lo stesso di proposito.

Svuotare `~/Library/Developer/Xcode/DerivedData` non tocca nessuna di quelle cartelle. Prima di decidere che la tua cache di build è piccola, cerca nei tuoi progetti cartelle `.build` e cartelle chiamate `DerivedData`.

## Eliminare DerivedData rende Xcode più veloce?

Non da sola. La prima build successiva è più lenta, perché nulla è in cache. Le build successive girano alla velocità usuale. Ciò che svuotarla può risolvere è uno stato rotto: risultati di indice obsoleti, una build che fallisce finché non parte pulita o anteprime che rifiutano di aggiornarsi. Se questo non è il tuo problema, l'unico guadagno è spazio su disco.

## Cosa fa LightMac con DerivedData

LightMac legge a quale progetto appartiene ciascuna cartella DerivedData. Quando il progetto è sparito dal disco, nulla ricostruirà mai quella cartella, quindi va nella pulizia con un clic subito. Quando il progetto esiste ancora, Pulizia nell'app lascia stare una cartella usata di recente mentre Xcode è aperto. Quando Xcode è chiuso può prendere la cartella di un progetto recente, e la build successiva sarà completa. Il comando `clm` aspetta che la cartella sia inutilizzata da 3 giorni. Tutto ciò che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto. L'elenco completo di cosa può pulire è in [Cosa pulisce LightMac](/it/safety/).

Le altre grandi cartelle Xcode funzionano diversamente. [I simulatori](/it/folders/xcode-simulators/) contengono app e dati che vi hai messo. [Il supporto dispositivi](/it/folders/xcode-device-support/) ritorna solo quando colleghi di nuovo quel dispositivo e [gli archivi](/it/folders/xcode-archives/) non ritornano mai. Quanto aspetti dopo aver eliminato ciascuna cartella da sviluppatore è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Apple, [Laboratorio di gruppo Xcode Tips and Tricks](https://developer.apple.com/videos/play/wwdc2026/8013/), sessione WWDC26 8013. Il menu Elimina Derived Data e quando il team Xcode pensa che dovresti usarlo.
- Apple, manpage `xcodebuild(1)` (`man xcodebuild` nel Terminale). `-derivedDataPath` imposta la cartella per i dati derivati.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), il motore di build dietro Xcode e, per impostazione predefinita, `swift build`. Confermato con `swift build --help` su Swift 6.4.
