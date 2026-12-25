---
title: "Posso eliminare node_modules in vecchi progetti? Controlla prima il lockfile"
description: Sì, se il progetto ha un lockfile. npm ci o il tuo gestore di pacchetti installa di nuovo lo stesso albero. Senza un lockfile, nulla può ripristinarlo esattamente.
date: 2026-12-18
path: <project>/node_modules
safe: Sì quando un lockfile si trova accanto ad esso. Senza un lockfile le stesse versioni non possono essere ripristinate, quindi lascialo stare.
comesBack: Alla prossima installazione, dal lockfile. Richiede la rete a meno che la cache del gestore di pacchetti non abbia i pacchetti.
lightmac: Elencato nella sua schermata. La Pulizia con un clic lo prende solo quando nessun file nel progetto è cambiato da 90 giorni, nulla ha il progetto aperto e un lockfile può ricrearlo.
---

Sì, puoi eliminare `node_modules` in un progetto che non tocchi da un po', purché un lockfile si trovi accanto ad esso. La cartella contiene le dipendenze installate di un progetto. Il lockfile registra esattamente quali versioni erano. Con `package.json` e il lockfile, un'installazione ricostruisce lo stesso albero. Senza il lockfile, non può.

## È sicuro eliminare node_modules?

È sicuro quando il progetto ha `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` o `yarn.lock`. Il tuo codice sorgente non è in `node_modules`. Controlla prima tre cose:

1. Il lockfile esiste ed è nella cartella del progetto, non solo in una cartella genitore.
2. Non hai modificato file dentro `node_modules`. Una patch fatta lì a mano va persa.
3. Il lockfile non ha modifiche non committate. Se le ha, la prossima installazione potrebbe non corrispondere all'albero che stai eliminando.

## Come recupero node_modules?

Con npm, esegui `npm ci`. La sua [documentazione](https://docs.npmjs.com/cli/v11/commands/npm-ci) dice che richiede un `package-lock.json` o `npm-shrinkwrap.json` esistente, rimuove un `node_modules` già presente ed esce con un errore se il lockfile e `package.json` non concordano, invece di riscrivere il lockfile. pnpm e Yarn leggono i propri lockfile e installano da essi allo stesso modo.

I pacchetti provengono dalla cache di download del gestore quando ci sono, e dalla rete quando non ci sono. Se hai svuotato anche quella cache, la prima installazione è un download completo. Entrambe le cartelle sono nella [pagina delle cache npm, pnpm e Yarn](/it/folders/npm-pnpm-yarn-caches/).

## Come trovo le cartelle node_modules sul mio Mac?

Questo comando legge soltanto. Elenca ogni cartella `node_modules` sotto una directory senza entrarci:

```
find ~/Developer -name node_modules -type d -prune
```

Sostituisci `~/Developer` con dove vivono i tuoi progetti. Per vedere le dimensioni, passa l'elenco a `du`:

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Scansionare così l'intera cartella home è lento. Inizia dalla cartella in cui conservi il codice.

## Perché molte cartelle node_modules sommano meno delle loro dimensioni?

Con pnpm, i file in `node_modules` sono hard link a una copia unica nello store. La [documentazione](https://pnpm.io/symlinked-node-modules-structure) di pnpm dice che ogni file di ogni pacchetto dentro `node_modules` è un hard link allo store indirizzabile per contenuto, e i collegamenti simbolici costruiscono solo il grafo delle dipendenze. Due progetti con lo stesso pacchetto condividono i blocchi disco. Quindi eliminare il `node_modules` di un progetto pnpm libera poco e i numeri in un elenco possono sommare più di ciò che recuperi.

npm e Yarn classic copiano i file, quindi la cartella di ciascun progetto occupa il proprio spazio. Per questo i vecchi progetti npm sono quelli grandi.

| Caso | Eliminarla? | Cosa ritorna |
| --- | --- | --- |
| Lockfile, nessuna modifica locale | Sì | Le stesse versioni, alla prossima installazione |
| Nessun lockfile | Lasciala stare | Una nuova installazione può scegliere versioni più recenti |
| Lockfile con modifiche non committate | Guarda prima | Ciò che dice il lockfile modificato |
| Progetto pnpm | Libera poco | Collegamenti allo store, di nuovo in pochi secondi |

## Cosa fa LightMac con node_modules

LightMac elenca le cartelle delle dipendenze nella sua schermata, con un proprio pulsante. La Pulizia con un clic prende le cartelle di un progetto solo quando tutto questo vale: nessun file nel progetto è cambiato da 90 giorni, nulla ha il progetto aperto (un editor, un terminale, un `node` in esecuzione), un lockfile può ricrearle e nulla di tuo è dentro. Un progetto senza lockfile non viene mai offerto e uno il cui lockfile ha modifiche non committate è lasciato a te. Rimuovere le dipendenze non tocca mai il tuo codice sorgente. Ciò che LightMac rimuove va nel Cestino e Annulla lo rimette al suo posto. Vedi [Cosa pulisce LightMac](/it/safety/).

Le cache proprie dei gestori di pacchetti sono separate e vengono svuotate separatamente: [cache npm, pnpm e Yarn](/it/folders/npm-pnpm-yarn-caches/). Un'altra cache che si riempie mentre lavori è [quella di Homebrew](/it/folders/homebrew-cache/). L'attesa per ciascuno è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Richiede un lockfile, rimuove il `node_modules` esistente, segnala un errore in caso di discordanza.
- pnpm, [Struttura node_modules collegata simbolicamente](https://pnpm.io/symlinked-node-modules-structure). I file sono hard link nello store.
