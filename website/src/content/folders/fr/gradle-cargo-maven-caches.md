---
title: "Puis-je supprimer ~/.gradle, ~/.cargo et ~/.m2 ? Ce que contient chacun"
description: Surtout oui. Les caches de téléchargement Gradle, Cargo et Maven se reconstruisent au prochain build, mais ~/.cargo/bin contient des outils que vous avez installés. Voici ce qu'est chaque dossier.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: Les caches à l'intérieur, oui. Pas ~/.cargo/bin, et pas les fichiers de configuration comme ~/.m2/settings.xml ou les scripts init de Gradle.
comesBack: Les dépendances se retéléchargent au prochain build, de sorte que le premier build ensuite est lent et a besoin du réseau.
lightmac: Nettoyer dans l'app prend les caches Gradle, Maven et Cargo, même utilisés récemment. Un CARGO_TARGET_DIR partagé est toujours à votre décision.
---

Surtout oui. `~/.gradle`, `~/.cargo` et `~/.m2` contiennent chacun un cache de téléchargement que l'outil de build remplit à nouveau au prochain build. Chacun contient aussi quelque chose qui n'est pas un cache : le dossier `bin` de Cargo contient des programmes que vous avez installés, et le `settings.xml` de Maven et les scripts init de Gradle sont de la configuration. Supprimez les dossiers de cache, pas tout le répertoire.

## Qu'y a-t-il dans ~/.gradle ?

C'est le dossier personnel de Gradle, et la [documentation Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) indique que `GRADLE_USER_HOME` peut le déplacer. Il contient :

| Dossier | Ce que c'est |
| --- | --- |
| `caches` | Dépendances téléchargées et autres caches |
| `wrapper/dists` | Versions de Gradle téléchargées par les wrappers de projets |
| `jdks` | JDK téléchargés pour les chaînes d'outils |
| `daemon` | Registre du démon et journaux |
| `init.d` | Vos scripts init globaux. Gardez-les. |
| `gradle.properties` | Vos réglages globaux, souvent avec des identifiants. Gardez-les. |

Gradle nettoie déjà. Selon sa documentation, les anciennes versions de wrapper publiées sont conservées 30 jours et les versions snapshot 7 jours, et le cache de dépendances abandonne les artefacts inutilisés depuis plus de 30 jours. Le nettoyage s'exécute en arrière-plan quand le démon s'arrête, au plus une fois toutes les 24 heures. Vous modifiez la rétention dans un script init sous `init.d`, par exemple `cache-settings.init.gradle.kts`, avec des réglages comme `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, et `cleanup = Cleanup.DISABLED` le désactive. Gradle dit que le nettoyage de cache ne peut être configuré que via des scripts init. Après un vidage manuel, un build lancé avec `--offline` échoue si un module n'est pas en cache.

## Qu'y a-t-il dans ~/.cargo ?

Le [dossier personnel](https://doc.rust-lang.org/cargo/guide/cargo-home.html) de Cargo contient :

| Dossier | Ce que c'est |
| --- | --- |
| `bin` | Des programmes installés avec `cargo install` ou `rustup`. Pas un cache. |
| `config.toml`, `credentials.toml` | Vos réglages Cargo et jetons de registre. Gardez-les. |
| `registry/index` | Les métadonnées des crates d'un registre |
| `registry/cache` | Les archives `.crate` téléchargées |
| `registry/src` | Ces archives, dépaquetées |
| `git/db`, `git/checkouts` | Les dépendances Git |

Le livre Cargo dit que vous pouvez en théorie supprimer n'importe quelle partie du cache, et Cargo restaurera les sources en dépaquetant une archive, en extrayant un dépôt ou en retéléchargeant. Cargo nettoie aussi tout seul. Il suit l'utilisation du cache global et supprime les fichiers téléchargés non utilisés depuis 3 mois et les fichiers qu'il peut régénérer sans le réseau après 1 mois. Cette vérification s'exécute au plus une fois par jour par défaut, et `cache.auto-clean-frequency` (ou `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) la modifie. Elle ne s'exécute pas hors ligne. La sortie de build dans le dossier `target` d'un projet n'est pas suivie : `cargo clean` la supprime, et `cargo clean -n` montre ce qu'elle supprimerait.

## Qu'y a-t-il dans ~/.m2 ?

Le dépôt local de Maven est `~/.m2/repository` par défaut, comme le documente [`localRepository`](https://maven.apache.org/settings.html). Maven dit qu'il met les téléchargements distants en cache et conserve les artefacts que vous avez construits localement et non publiés. Son guide dit que vous n'avez pas besoin de le gérer, « sauf le vider si vous manquez d'espace disque ». Le piège est la deuxième partie. Un artefact que vous avez construit avec `mvn install` et jamais publié n'existe que là, alors regardez avant de supprimer le dossier. À côté, `~/.m2/settings.xml` et `settings-security.xml` contiennent vos réglages et mots de passe chiffrés ; ils ne font pas partie du dépôt et doivent rester.

Pour un vidage plus étroit, l'objectif [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) du plug-in de dépendances supprime les dépendances du projet courant du dépôt local :

```
mvn dependency:purge-local-repository -DreResolve=false
```

Par défaut, il les résout à nouveau après la suppression, et `-DreResolve=false` désactive cela. Hors d'un projet, `-DmanualInclude=group:artifact` nomme quoi supprimer.

## Comment vérifier les tailles d'abord ?

Ceux-ci ne font que lire :

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Ensuite `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` montre les parties qui peuvent partir. Aucun de ces dossiers n'existait sur le Mac que nous avons mesuré, de sorte que nous n'avons aucune taille à citer.

## Ce que LightMac fait avec ces caches

Nettoyer dans l'app prend `~/.gradle/caches`, `native`, `wrapper/dists` et `jdks`, le `~/.m2/repository` et `wrapper/dists` de Maven, et le `registry` (cache, src, index) et `git` de Cargo, même utilisés récemment. La commande `clm` attend qu'ils soient inutilisés depuis 3 jours. L'exception est un `~/.m2/repository` qui contient vos propres builds locaux (voir plus bas). Les journaux du démon Gradle plus vieux que 7 jours comptent comme fichiers indésirables. Un `CARGO_TARGET_DIR` partagé entre projets est toujours à votre décision. Il ne touche jamais à `~/.cargo/bin`. Tout ce qui est supprimé va dans la Corbeille, et Annuler le remet en place. Voir [Ce que LightMac nettoie](/fr/safety/).

Les builds locaux non publiés de Maven sont la seule chose de ces dossiers qu'un téléchargement ne peut pas remplacer. Si `~/.m2/repository` contient quoi que ce soit placé là par `mvn install` ou `publishToMavenLocal`, LightMac met tout le dossier en révision et ne le coche jamais. S'il ne contient que des téléchargements, il est traité comme les autres caches. Voir aussi : [caches npm, pnpm et Yarn](/fr/folders/npm-pnpm-yarn-caches/) et [le cache Homebrew](/fr/folders/homebrew-cache/). L'attente pour chacun se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Gradle, [Répertoire personnel Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) et [Mise en cache des dépendances](https://docs.gradle.org/current/userguide/dependency_caching.html). Disposition, valeurs par défaut de rétention, réglages des scripts init, `--offline`.
- Cargo, [Dossier personnel Cargo](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Configuration : cache](https://doc.rust-lang.org/cargo/reference/config.html) et [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Dossiers, âges et fréquence du nettoyage automatique.
- Maven, [Introduction aux dépôts](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Réglages](https://maven.apache.org/settings.html) et [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
