---
title: Cosa un pulitore per Mac non deve mai eliminare
description: Un pulitore per Mac dovrebbe nominare ogni file, dire a chi appartiene e spostarlo nel Cestino. Foto, chiavi, posta e un database travestito da cache restano.
date: 2026-12-10
updated: 2026-12-24
---

Foto, posta, chiavi e archivi di password non sono junk. Una cartella chiamata Cache non è una cache quando contiene un database. Il test è noioso: il pulitore deve nominare il file e dire a chi appartiene. Una cifra in gigabyte senza un percorso accanto non è un motivo per eliminare nulla. I file rimossi vanno nel Cestino.

## File che un pulitore deve rifiutare

La guida Apple sull'archiviazione traccia la linea. I Dati di sistema sono una riga residua: log, cache, file di memoria virtuale, font, file di supporto delle app, plug-in. [Non puoi gestire quella categoria.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Gestisci i tuoi file nel Finder o nell'app che li ha creati. Un pulitore che offre "Dati di sistema" come un unico blocco selezionato ha già superato quella linea, perché non può dirti quale file intende. La mappa di quella riga è in [Cosa sono i Dati di sistema sul tuo Mac e come ridurli](/it/articles/what-system-data-on-your-mac-is-made-of/).

Il Cestino è una regola diversa, tratta dall'articolo Apple sull'archiviazione piuttosto che dal paragrafo sui Dati di sistema. Spostare un file lì [non libera lo spazio](https://support.apple.com/en-us/102624) finché non lo svuoti. Fastidioso, se volevi i gigabyte subito. È anche il motivo per cui puoi rimettere il file al suo posto. Uno strumento che elimina direttamente può dichiarare lo spazio immediatamente e poi non c'è nulla da ripristinare.

Questi restano, anche se un'analisi li ha trovati. L'elenco è quello usato dalla protezione alla rimozione di LightMac. Viene controllato quando il piano viene creato e di nuovo subito prima che qualsiasi cosa si sposti. Se il file è cambiato nel frattempo, resta. Se l'elenco dei file aperti non può essere letto, nulla si sposta.

| Lascia stare questo | Perché |
| --- | --- |
| Documenti, Desktop, Immagini, Musica, Film, Pubblica | Sono i tuoi file. Un pulitore che li offre mira alla cosa sbagliata. |
| Librerie Foto, Musica, TV e iMovie, ovunque si trovino | Una `.photoslibrary` è la libreria, anche se non si trova in Immagini. |
| Posta, Messaggi, calendari, contatti e dati degli account | Vivono sotto `~/Library` e sembrano tecnici. Sono la posta e i messaggi. |
| Keychain, `~/.ssh`, `~/.gnupg`, archivi di password, `~/.aws`, `~/.kube` | È così che accedi. Perderla non è una ricostruzione di cache. |
| Backup di iPhone e iPad | `~/Library/Application Support/MobileSync` è una copia del telefono. |
| iCloud Drive e Archiviazione cloud | Queste cartelle sono ciò che macOS sta sincronizzando. |
| Profili del browser | Cronologia, accessi salvati, segnalibri. Al loro interno, solo le cartelle che sono davvero cache (Cache, Code Cache, GPUCache e la cache dei service worker) sono lecite. |
| Il Cestino | Svuotarlo è una decisione separata. Una pulizia non può prenderla. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | Quello è macOS. |

Qualsiasi cosa fuori dalla tua cartella home, inclusi `/Library` e `/Applications`, è esclusa anche da una pulizia con un clic. L'unica eccezione sono i tuoi file temporanei, che macOS tiene in `/var/folders`. Disinstallare un'app è un lavoro diverso e deve comunque nominare ogni residuo.

## È sicuro eliminare ~/Library/Caches?

Sì, per un'app che non è in esecuzione. `~/Library/Caches` è davvero una cache. Apple la tratta così e un'app dovrebbe sopravvivere a perderla. Il primo avvio successivo è più lento. Questo è tutto il costo. Hai scambiato spazio su disco per un'attesa. La pagina Apple su un Mac lento elenca un disco pieno, la memoria, un'app che non è adatta alla macchina, app lasciate in esecuzione e Utility Disco. [Un pulitore non è nell'elenco.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` è diverso. Le app conservano database lì. Una cartella con "Cache" nel nome, accanto a un file SQLite, un file Realm, un database KeePass (`.kdbx`) o una tabella LevelDB (`.ldb`, il modo in cui molte app Electron conservano i propri dati), non è sicura da spazzare via per il nome.

LightMac lascia quella cartella da decidere a te. Viene mostrata. Non è selezionata. Se l'analisi non riesce a leggere l'intera cartella, o la cartella è troppo grande per finire di controllarla, accade la stessa cosa: resta non selezionata. Indovinare "probabilmente a posto" è come un archivio di posta o una cronologia chat finisce chiamato junk.

Immagini disco e pacchetti di installazione ricevono lo stesso trattamento quando si trovano fuori da `~/Library`: `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw` e il resto. Un pacchetto può essere un download che puoi recuperare di nuovo. Può anche essere l'unica copia di qualcosa che hai costruito. La pulizia con un clic non può scegliere.

Altre due cose che le persone incontrano su un Mac da sviluppatore e che non appartengono allo stesso clic. Una cartella di progetto con modifiche git non committate resta da scegliere per te. Lo stesso vale per i modelli di IA locali (Ollama, LM Studio, una cache Hugging Face). Sono grandi, possono essere scaricati di nuovo e non sono comunque log. I vecchi alberi `node_modules` sono un elenco separato, con un proprio pulsante, perché un lockfile mancante significa che potrebbero non ritornare.

## Come faccio a sapere se un pulitore per Mac è sicuro?

Guarda una riga.

Un percorso che riconosci è un inizio. Un motivo è la riga successiva: cache che ricresce, programma di installazione per un'app che hai già, residuo di un'app che non esiste più. "Junk di sistema" e "200 GB di disordine" non sono motivi. Sono la categoria che Apple ti ha già detto di non gestire come categoria.

Nulla in quell'elenco dovrebbe essere selezionato per te se perderlo costerebbe dati reali. Log, file temporanei e cache senza nulla da ricostruire possono esserlo. File che potresti ancora desiderare non possono. La pulizia con un clic di LightMac prende gli elementi inutilizzati, e l'app seleziona anche le cache usate di recente che si rigenerano da sole. Gli elementi da revisionare sono in un secondo elenco. Lo apri tu. Li selezioni tu. Il pulsante che hai già premuto non li include.

Poi guarda dove va il file. Il Cestino, con un modo per rimetterlo al suo posto, è il minimo.

Svuotare una cache reale ti restituisce spazio su disco. L'app spende poi tempo a ricostruire quella cache. Non rende il Mac più veloce. Se la macchina è lenta e il disco è mezzo vuoto, la causa è uno dei controlli in [Perché il mio Mac è lento?](/it/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Fonti

- Apple, [Modificare le impostazioni di Archiviazione su Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). I Dati di sistema "non possono essere gestiti" come categoria.
- Apple, [Liberare spazio di archiviazione su Mac](https://support.apple.com/en-us/102624). Aggiornato il 16 ottobre 2026. Il Cestino trattiene i byte finché non lo svuoti.
- Apple, [Se il tuo Mac funziona lentamente](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
