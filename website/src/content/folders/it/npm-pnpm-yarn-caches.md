---
title: "Posso eliminare la cache npm, pnpm e Yarn? Percorsi e comandi"
description: Sì. Le cache npm, pnpm e Yarn contengono solo download, quindi la prossima installazione li scarica di nuovo. Ecco i percorsi, i comandi giusti e perché _npx è diverso.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Sì per le cache di download. La prossima installazione scarica di nuovo. ~/.npm/_npx è diverso, perché npx esegue strumenti da lì.
comesBack: Un download alla prossima installazione, quindi ti serve la rete una volta per ciascun pacchetto che usi.
lightmac: Pulizia nell'app prende le cache di download npm, pnpm e Yarn, anche usate di recente. Gli strumenti npx e la cache globale Yarn Berry aspettano te.
measured: 65 MB in ~/.npm/_cacache e 13 GB nello store pnpm (v3 5.3 GB, v10 148 MB, v11 7.7 GB), su uno dei nostri Mac a dicembre 2026
---

Sì, puoi eliminare le cache npm, pnpm e Yarn. Contengono pacchetti che il gestore ha scaricato, quindi il risultato peggiore è un download alla tua prossima installazione. I tuoi progetti, le loro cartelle `node_modules` e i loro lockfile non sono lì dentro. L'unica cartella nella stessa area che non è una semplice cache è `~/.npm/_npx`, trattata più sotto.

## Dove ciascun gestore di pacchetti conserva la sua cache?

| Gestore | Percorso predefinito su macOS | Chiedilo allo strumento |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

La [documentazione](https://docs.npmjs.com/cli/v11/commands/npm-cache) di npm colloca la cache in `~/.npm` sui sistemi POSIX, con i dati in una cartella chiamata `_cacache`. L'[impostazione dello store](https://pnpm.io/settings/store) di pnpm vale per impostazione predefinita `~/Library/pnpm/store` su macOS, a meno che `$PNPM_HOME` o `$XDG_DATA_HOME` sia impostato. Se il tuo percorso differisce, quelle variabili o un'impostazione `storeDir` sono il motivo. Chiedilo allo strumento, come nella tabella, invece di presumere.

## Come svuoto la cache npm?

Esegui `npm cache clean --force`. La documentazione npm chiama la pulizia "tipicamente non necessaria", perché la cache si autoripara e i dati corrotti vengono eliminati e scaricati di nuovo. Il flag `--force` è richiesto perché la cache dovrebbe essere svuotata solo per recuperare spazio su disco.

Per controllarla invece, esegui `npm cache verify`. Funziona offline, rimuove i dati non più necessari e verifica l'integrità di ciò che resta. Su uno dei nostri Mac `~/.npm/_cacache` conteneva 65 MB, quindi per molte persone questa è quella piccola.

## Come svuoto lo store pnpm?

Esegui `pnpm store prune`. Rimuove i pacchetti che nessun progetto sul sistema usa. La [documentazione dello store](https://pnpm.io/cli/store) di pnpm dice che il prune non ha effetti collaterali sui tuoi progetti e un pacchetto che ha rimosso viene scaricato di nuovo quando serve. Dice anche che pnpm conserva le vecchie versioni dopo un aggiornamento, quindi i pacchetti inutilizzati si accumulano finché non fai prune.

pnpm risparmia disco [collegando rigidamente](https://pnpm.io/symlinked-node-modules-structure) ogni file in `node_modules` a una copia unica nello store. Questo ha due conseguenze. Il `node_modules` di un progetto occupa da solo poco spazio extra. E un pacchetto che qualsiasi progetto collega ancora non è inutilizzato, quindi il prune lo lascia.

Su uno dei nostri Mac lo store era di 13 GB, in tre cartelle chiamate per la versione dello store: v3 a 5.3 GB, v10 a 148 MB e v11 a 7.7 GB. `pnpm store path` stampa quello che ora usa il tuo pnpm. Non abbiamo trovato documentazione pnpm che spieghi le cartelle di versioni più vecchie, quindi tratta le altre due come residui da controllare, non come provatamente sicure per il prune. Sono dati di download come il resto, ma il modo per esserne sicuri è `pnpm store path`, poi uno sguardo a cos'altro sta accanto.

## Come svuoto la cache Yarn?

In Yarn classic, `yarn cache clean` [svuota la cache globale](https://classic.yarnpkg.com/en/docs/cli/cache) e il prossimo `yarn install` la riempie di nuovo. `yarn cache dir` stampa dove si trova e `yarn cache list` elenca i pacchetti che contiene. Puoi anche dare nomi di moduli per pulire solo quelli.

In Yarn Berry il comando si comporta diversamente. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) rimuove la cache per progetto per impostazione predefinita, `--mirror` rimuove invece lo specchio globale e `--all` rimuove entrambi. Con `enableGlobalCache: true` predefinito, Yarn conserva i [file in cache nella sua cartella globale](https://yarnpkg.com/configuration/yarnrc) invece che nel progetto e `globalFolder` imposta dove si trova. Esegui `yarn install` dopo averla pulita.

## Perché ~/.npm/_npx è diverso?

Non è una cache di download nello stesso senso. `npx` installa uno strumento lì ed esegue da quella cartella. I server MCP che si avviano con `npx` sono un esempio. Se elimini la cartella mentre uno è in esecuzione, quello strumento perde i suoi moduli. npm ha comandi propri per essa: `npm cache npx ls` elenca le voci, `npm cache npx rm` ne rimuove alcune o tutte e `npm cache npx info` ne mostra una. Chiudi prima gli strumenti che la usano.

## Cosa fa LightMac con queste cache

La cache npm (`~/.npm/_cacache` e `_prebuilds`), lo store pnpm e la sua cache dei metadati, le installazioni pnpm `dlx` e la cache Yarn classic sono cache di download che Pulizia nell'app prende, anche usate di recente. Il comando `clm` aspetta che siano inutilizzate da 3 giorni. `~/.npm/_npx` e la cache globale Yarn Berry (`~/.yarn/berry/cache`) sono contrassegnate come da revisionare, quindi aspettano te. Tutto ciò che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto. L'elenco è in [Cosa pulisce LightMac](/it/safety/).

Correlati: le cartelle di progetto che queste cache alimentano sono nella [pagina node_modules](/it/folders/node-modules/) e le altre cache dei pacchetti sono in [la cache Homebrew](/it/folders/homebrew-cache/) e [Gradle, Cargo e Maven](/it/folders/gradle-cargo-maven-caches/). L'attesa per ciascuno è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- npm, [cache npm](https://docs.npmjs.com/cli/v11/commands/npm-cache). Posizione, `clean --force`, `verify`, sottocomandi `npx`, autoriparazione.
- pnpm, [store pnpm](https://pnpm.io/cli/store) e [impostazioni dello store](https://pnpm.io/settings/store). `store path`, `store prune`, `storeDir` predefinito.
- pnpm, [Struttura node_modules collegata simbolicamente](https://pnpm.io/symlinked-node-modules-structure). Hard link allo store.
- Yarn classic, [cache yarn](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) e [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Controllato localmente: `npm cache --help`, `du -sh`.
