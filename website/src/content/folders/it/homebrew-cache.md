---
title: "Posso eliminare la cache Homebrew? brew cleanup e dove vive"
description: Sì. ~/Library/Caches/Homebrew contiene solo download. Esegui brew cleanup, aggiungi --prune=all per svuotarla e usa prima -n per vedere cosa andrebbe via.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Sì. Contiene bottle, cask scaricati e metadati. Il software installato vive altrove.
comesBack: Un download, alla prossima volta che reinstalli o aggiorni un pacchetto il cui file è stato rimosso.
lightmac: Pulizia nell'app prende i download Homebrew (downloads e Cask), anche recenti.
measured: 2.7 GB in ~/Library/Caches/Homebrew, di cui downloads erano 2.3 GB, su uno dei nostri Mac a dicembre 2026
---

Sì, puoi eliminare la cache Homebrew. `~/Library/Caches/Homebrew` contiene i file che Homebrew ha scaricato, quindi rimuoverli costa un download se reinstalli quel pacchetto in seguito. Le tue formulae e i tuoi cask installati sono nel prefisso di Homebrew, non in questa cartella. Il modo più sicuro per svuotarla è il `brew cleanup` di Homebrew stesso.

## Dove si trova la cache Homebrew?

Chiedilo a Homebrew:

```
brew --cache
```

Su macOS il valore predefinito è `~/Library/Caches/Homebrew`. Il [manpage Homebrew](https://docs.brew.sh/Manpage) dice che `$HOMEBREW_CACHE` la imposta ("Usa questa directory come cache di download"), quindi una risposta diversa significa che quella variabile è impostata. Su uno dei nostri Mac la cartella era di 2.7 GB e 2.3 GB erano in `downloads`.

## Cosa rimuove brew cleanup?

Secondo `brew help cleanup`, rimuove file di lock obsoleti e download datati per tutte le formulae e i cask, e vecchie versioni delle formulae installate. Con nomi dopo di esso, lo fa solo per quei pacchetti. Rimuove anche i download più vecchi di 120 giorni. Puoi cambiare quel limite con `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`.

Il semplice `brew cleanup` è conservativo di proposito. Un download recente, o per la versione che hai installato, può restare.

## Come libero più spazio?

Usa le opzioni, in quest'ordine:

| Comando | Cosa fa |
| --- | --- |
| `brew cleanup -n` | Prova a secco. Mostra cosa verrebbe rimosso, non rimuove nulla. |
| `brew cleanup` | La pulizia standard descritta sopra. |
| `brew cleanup --prune=all` | Rimuove tutti i file in cache. `--prune=<days>` rimuove quelli più vecchi di quel numero di giorni. |
| `brew cleanup -s` | Pulisce a fondo la cache, inclusi i download per le versioni più recenti. I download per formulae e cask installati sono comunque conservati. |
| `brew cleanup --prune-prefix` | Rimuove solo collegamenti simbolici e directory dal prefisso e non rimuove altri file. |

Esegui prima `brew cleanup -n`. `-n` è l'abbreviazione di `--dry-run` ed è l'unico comando qui che non può costarti nulla.

Se vuoi la cartella sparita del tutto, lo stesso testo di aiuto dà `rm -rf "$(brew --cache)"`. Salta il Cestino e i comandi semplici qui sopra fanno il lavoro con meno rischio.

## Homebrew pulisce da sé?

In parte. Dopo `brew install`, `brew upgrade` e `brew reinstall`, Homebrew esegue la pulizia per i pacchetti che ha toccato, a meno che `$HOMEBREW_NO_INSTALL_CLEANUP` sia impostato. Una pulizia completa avviene anche dopo il numero di giorni in `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, che per impostazione predefinita è 30. Poiché quelle esecuzioni sono legate a installazioni e aggiornamenti, un Mac dove usi raramente `brew` conserva vecchi download a lungo. È così che una cache raggiunge qualche gigabyte.

## Cosa succede se la elimino e reinstallo?

Nulla si rompe. Homebrew scarica di nuovo il file bottle o cask. Paghi il tempo di download.

## Cosa fa LightMac con la cache Homebrew

LightMac tratta `~/Library/Caches/Homebrew/downloads` e la cartella `Cask` come download che possono essere recuperati di nuovo e Pulizia nell'app li prende, anche se usati di recente. Il comando `clm` aspetta che siano inutilizzati da 3 giorni. Tutto ciò che rimuove va nel Cestino e Annulla lo rimette al suo posto. La pulizia non esegue mai `brew install`, `uninstall` o `upgrade`. Cosa può pulire è in [Cosa pulisce LightMac](/it/safety/).

Le altre cache dei pacchetti sono nelle loro pagine: [npm, pnpm e Yarn](/it/folders/npm-pnpm-yarn-caches/) e [Gradle, Cargo e Maven](/it/folders/gradle-cargo-maven-caches/). L'attesa per ciascuno è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). Opzioni `brew cleanup`, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Controllato localmente: `brew help cleanup`, `brew --cache`, `du -sh`.
