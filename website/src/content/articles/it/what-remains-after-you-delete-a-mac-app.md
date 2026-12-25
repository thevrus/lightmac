---
title: Cosa resta dopo aver eliminato un'app per Mac
description: Trascinare un'app per Mac nel Cestino rimuove l'app. Preferenze, file di supporto, elementi di login e un record Homebrew possono restare. Ecco cosa controllare prima.
date: 2026-12-10
updated: 2026-12-24
---

Trascinare un'app per Mac nel Cestino rimuove l'app. [Apple dice](https://support.apple.com/en-us/102610) che un programma di disinstallazione fornito con l'app è migliore, perché può anche rimuovere elementi di login e file conservati altrove. Senza uno, restano preferenze, file di supporto e a volte un record del gestore di pacchetti. Una cartella che condivide solo il nome dell'app può appartenere a un'altra app.

## Trascinare un'app nel Cestino la disinstalla?

Chiudi prima l'app. Se ha fornito un programma di disinstallazione o un comando di disinstallazione dentro l'app, [la pagina di Apple](https://support.apple.com/en-us/102610) (aggiornata l'8 giugno 2026) dice di usare quello. È il percorso che conosce elementi di login, estensioni e dati conservati fuori dall'app.

Se non esiste un programma di disinstallazione, trascina l'app nel Cestino o scegli File > Sposta nel Cestino. Questo rimuove l'app. Non rimuove i documenti che hai creato con essa e non annulla un abbonamento acquistato al suo interno. Lo spazio su disco ritorna quando svuoti il Cestino, il che è un passaggio separato. Puoi ancora rimettere l'app al suo posto fino ad allora.

Le app di cui macOS ha bisogno, inclusi Mail, Musica e le altre che Apple elenca, non possono essere rimosse in questo modo. Nemmeno nulla nella cartella Sistema.

## Dove le app per Mac lasciano file?

macOS si aspetta che un'app conservi i suoi file di lavoro fuori dall'app stessa, sotto `~/Library`. Dopo che l'app è sparita, quelle cartelle ci sono ancora:

| Cartella | Cosa contiene di solito | Prima di rimuoverla |
| --- | --- | --- |
| `Caches` | File che l'app può ricostruire | Ragionevole una volta sicuro che non reinstalli domani |
| `Preferences` | Un `.plist` chiamato con l'id del bundle dell'app | Le tue impostazioni. Sparite significa che la prossima installazione parte pulita |
| `Application Support` | Database, download e a volte l'unica copia del tuo lavoro | Aprila. Non rimuovere la cartella perché il nome sembra giusto |
| `Containers` | I file privati di un'app con sandbox | Abbina l'id del bundle, non un nome breve |
| `Group Containers` | File condivisi da più app dello stesso sviluppatore | Lasciala se usi ancora una di quelle app |
| `LaunchAgents` | Un helper che può ancora avviarsi all'accesso | L'app è sparita. L'helper potrebbe non esserlo |
| `Logs`, Stato salvato delle app | Piccoli file diagnostici e posizioni delle finestre | Poca posta in gioco. Nomina comunque il file prima che si sposti |

L'id del bundle è il nome affidabile. Quello di Spotify è `com.spotify.client`, non "Spotify". Una ricerca per il nome breve troverà anche cartelle che contengono semplicemente quelle lettere.

## Un nome breve prende l'app sbagliata

macOS non conserva un elenco di quali file appartengono a quale app. Gli abbinatori confrontano nomi e id dei bundle e quel confronto fallisce in modi ordinari.

In un [thread del 18 dicembre 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) su quale programma di disinstallazione rimuove di più, qualcuno ha scritto che rimuovere Zed, l'editor, aveva preso anche file per Zen, il browser. I nomi differiscono di una lettera. Più corrispondenze significa più possibilità di prendere un vicino.

LightMac conserva un livello di affidabilità su ogni residuo e trattiene un file quando un'altra app installata lo usa ancora. Un file condiviso viene mostrato. Non viene selezionato. Un contenitore di gruppo di cui una seconda app dello stesso sviluppatore ha ancora bisogno è quel tipo di file.

## Perché Homebrew elenca ancora un'app che ho eliminato?

Se hai installato l'app con Homebrew, trascinarla nel Cestino lascia il record proprio di Homebrew, di solito sotto `Caskroom`. Finché quella cartella resta, `brew list --cask` mostra ancora l'app e un collegamento nella cartella bin può puntare a un file che non esiste più.

Quel record appartiene al Cestino con l'app solo quando è solo di questa app. Se il cask ha anche installato un'app che usi ancora, il record resta. LightMac segue quella divisione. Offre la cartella Caskroom quando ricevuta, collegamenti e percorso dell'app nominano tutti questa app e nient'altro, e trattiene la cartella quando un'app sorella è ancora installata. Non esegue `brew uninstall --zap`. Quel comando elimina per sempre, oltre il Cestino e oltre i file trattenuti perché un'altra app ne aveva ancora bisogno.

`brew list --cask` legge soltanto. È il controllo, non la pulizia.

## Cosa controllare su una riga

Quattro domande, in ordine.

Il percorso nomina l'id del bundle di questa app, o una cartella che è chiaramente solo sua. Un nome breve, o `Contents`, non basta.

Nessun'altra app installata usa la cartella. I contenitori di gruppo e una seconda app dello stesso programma di installazione falliscono questo punto.

Il file non è il tuo lavoro che indossa il nome dell'app. Un database dentro Application Support può essere l'unica copia di una libreria. Quel caso è trattato in [Cosa un pulitore per Mac non deve mai eliminare](/it/articles/what-a-mac-cleaner-must-never-delete/).

Va nel Cestino, non direttamente fuori dal disco. Svuoti il Cestino in seguito, dopo che le altre app sono state avviate.

Gli elementi di login lasciati dietro sono gli stessi residui in un altro elenco. Come vedere cosa si avvia ancora con il Mac è in [Cosa si avvia con il tuo Mac oltre ad Apple](/it/articles/what-starts-with-your-mac-besides-apple/).

## Fonti

- Apple, [Eliminare o disinstallare app su Mac](https://support.apple.com/en-us/102610). Aggiornato l'8 giugno 2026. Usa il programma di disinstallazione dell'app quando ne ha uno. Trascinare nel Cestino non rimuove i documenti che hai creato né annulla un abbonamento.
- r/macapps, [quale programma di disinstallazione rimuove più file, 18 dicembre 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Rimuovere Zed ha preso anche Zen.
