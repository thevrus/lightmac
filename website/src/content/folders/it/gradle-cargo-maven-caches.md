---
title: "Posso eliminare ~/.gradle, ~/.cargo e ~/.m2? Cosa contiene ciascuno"
description: Soprattutto sì. Le cache di download Gradle, Cargo e Maven si ricostruiscono alla prossima build, ma ~/.cargo/bin contiene strumenti che hai installato. Ecco cosa è ciascuna cartella.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: Le cache al loro interno, sì. Non ~/.cargo/bin e non file di configurazione come ~/.m2/settings.xml o script init di Gradle.
comesBack: Le dipendenze vengono scaricate di nuovo alla prossima build, quindi la prima build successiva è lenta e richiede la rete.
lightmac: Pulizia nell'app prende le cache Gradle, Maven e Cargo, anche usate di recente. Un CARGO_TARGET_DIR condiviso è sempre una tua scelta.
---

Soprattutto sì. `~/.gradle`, `~/.cargo` e `~/.m2` contengono ciascuno una cache di download che lo strumento di build riempie di nuovo alla prossima build. Ciascuno contiene anche qualcosa che non è una cache: la cartella `bin` di Cargo ha programmi che hai installato e `settings.xml` di Maven e gli script init di Gradle sono configurazione. Elimina le cartelle cache, non l'intera directory.

## Cosa c'è in ~/.gradle?

Questa è la home utente di Gradle e la [documentazione Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) dice che `GRADLE_USER_HOME` può spostarla. Contiene:

| Cartella | Cos'è |
| --- | --- |
| `caches` | Dipendenze scaricate e altre cache |
| `wrapper/dists` | Versioni di Gradle scaricate dai wrapper dei progetti |
| `jdks` | JDK scaricati per le toolchain |
| `daemon` | Registro del daemon e log |
| `init.d` | I tuoi script init globali. Conservala. |
| `gradle.properties` | Le tue impostazioni globali, spesso con credenziali. Conservala. |

Gradle pulisce già da sé. Secondo la sua documentazione, le versioni wrapper rilasciate inutilizzate sono conservate per 30 giorni e le versioni snapshot per 7, e la cache delle dipendenze elimina gli artefatti inutilizzati da più di 30 giorni. La pulizia avviene in background quando il daemon si ferma, al massimo una volta ogni 24 ore. Cambi la conservazione in uno script init sotto `init.d`, per esempio `cache-settings.init.gradle.kts`, con impostazioni come `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, e `cleanup = Cleanup.DISABLED` la disattiva. Gradle dice che la pulizia della cache può essere configurata solo tramite script init. Dopo una cancellazione manuale, una build eseguita con `--offline` fallisce se un modulo non è in cache.

## Cosa c'è in ~/.cargo?

La [cartella home](https://doc.rust-lang.org/cargo/guide/cargo-home.html) di Cargo contiene:

| Cartella | Cos'è |
| --- | --- |
| `bin` | Programmi installati con `cargo install` o `rustup`. Non è una cache. |
| `config.toml`, `credentials.toml` | Le tue impostazioni Cargo e i token del registro. Conservali. |
| `registry/index` | Metadati dei crate in un registro |
| `registry/cache` | Archivi `.crate` scaricati |
| `registry/src` | Quegli archivi, spacchettati |
| `git/db`, `git/checkouts` | Dipendenze Git |

Il libro Cargo dice che puoi in teoria rimuovere qualsiasi parte della cache e Cargo ripristinerà i sorgenti spacchettando un archivio, facendo il checkout di un repository o scaricando di nuovo. Cargo pulisce anche da sé. Traccia l'uso della cache globale ed elimina i file scaricati non usati da 3 mesi e i file che può rigenerare senza rete dopo 1 mese. Quel controllo avviene al massimo una volta al giorno per impostazione predefinita e `cache.auto-clean-frequency` (o `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) lo cambia. Non avviene offline. L'output di build nella cartella `target` di un progetto non è tracciato: `cargo clean` lo rimuove e `cargo clean -n` mostra cosa eliminerebbe.

## Cosa c'è in ~/.m2?

Il repository locale Maven è `~/.m2/repository` per impostazione predefinita, come documenta [`localRepository`](https://maven.apache.org/settings.html). Maven dice che mette in cache i download remoti e conserva artefatti che hai costruito localmente e non hai rilasciato. La sua guida dice che non devi gestirlo, "tranne svuotarlo se sei a corto di spazio su disco". Il problema è la seconda parte. Un artefatto che hai costruito con `mvn install` e mai pubblicato esiste solo lì, quindi guarda prima di eliminare la cartella. Accanto, `~/.m2/settings.xml` e `settings-security.xml` contengono le tue impostazioni e password crittografate; non fanno parte del repository e dovrebbero restare.

Per una cancellazione più ristretta, l'obiettivo [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) del plug-in delle dipendenze rimuove le dipendenze del progetto corrente dal repository locale:

```
mvn dependency:purge-local-repository -DreResolve=false
```

Per impostazione predefinita le risolve di nuovo dopo l'eliminazione e `-DreResolve=false` lo disattiva. Fuori da un progetto, `-DmanualInclude=group:artifact` nomina cosa rimuovere.

## Come controllo prima le dimensioni?

Questi leggono soltanto:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Poi `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` mostra le parti che possono andare. Nessuna di queste cartelle esisteva sul Mac che abbiamo misurato, quindi non abbiamo una dimensione da citare.

## Cosa fa LightMac con queste cache

Pulizia nell'app prende `~/.gradle/caches`, `native`, `wrapper/dists` e `jdks`, `~/.m2/repository` di Maven e `wrapper/dists`, e `registry` (cache, src, index) e `git` di Cargo, anche se usati di recente. Il comando `clm` aspetta che siano inutilizzati da 3 giorni. L'eccezione è un `~/.m2/repository` che contiene le tue build locali (vedi sotto). I log del daemon Gradle più vecchi di 7 giorni contano come junk. Un `CARGO_TARGET_DIR` condiviso tra progetti è sempre una tua scelta. Non tocca mai `~/.cargo/bin`. Tutto ciò che viene rimosso va nel Cestino e Annulla lo rimette al suo posto. Vedi [Cosa pulisce LightMac](/it/safety/).

Le build locali non rilasciate di Maven sono l'unica cosa in queste cartelle che un download non può sostituire. Se `~/.m2/repository` contiene qualcosa messo lì da `mvn install` o `publishToMavenLocal`, LightMac mette l'intera cartella in revisione e non la seleziona mai. Se contiene solo download, viene trattata come le altre cache. Correlati: [cache npm, pnpm e Yarn](/it/folders/npm-pnpm-yarn-caches/) e [la cache Homebrew](/it/folders/homebrew-cache/). L'attesa per ciascuno è in [File da sviluppatore su un Mac: cosa puoi eliminare e cosa ritorna](/it/articles/what-developer-files-on-a-mac-come-back/).

## Fonti

- Gradle, [Directory della home utente Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) e [Caching delle dipendenze](https://docs.gradle.org/current/userguide/dependency_caching.html). Layout, valori predefiniti di conservazione, impostazioni degli script init, `--offline`.
- Cargo, [Cargo Home](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Configurazione: cache](https://doc.rust-lang.org/cargo/reference/config.html) e [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Cartelle, età e frequenza della pulizia automatica.
- Maven, [Introduzione ai repository](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Impostazioni](https://maven.apache.org/settings.html) e [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
