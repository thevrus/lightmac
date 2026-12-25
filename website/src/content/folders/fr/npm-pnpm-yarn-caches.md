---
title: "Puis-je supprimer le cache npm, pnpm et Yarn ? Chemins et commandes"
description: Oui. Les caches npm, pnpm et Yarn ne contiennent que des téléchargements, de sorte que la prochaine installation les récupère à nouveau. Voici les chemins, les bonnes commandes, et pourquoi _npx est différent.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Oui pour les caches de téléchargement. La prochaine installation récupère à nouveau. ~/.npm/_npx est différent, parce que npx y exécute des outils.
comesBack: Un téléchargement à la prochaine installation, de sorte qu'il vous faut le réseau une fois pour chaque paquet que vous utilisez.
lightmac: Nettoyer dans l'app prend les caches de téléchargement npm, pnpm et Yarn, même utilisés récemment. Les outils npx et le cache global Yarn Berry attendent votre choix.
measured: 65 MB dans ~/.npm/_cacache, et 13 GB dans le store pnpm (v3 5.3 GB, v10 148 MB, v11 7.7 GB), sur l'un de nos Mac en décembre 2026
---

Oui, vous pouvez supprimer les caches npm, pnpm et Yarn. Ils contiennent des paquets que le gestionnaire a téléchargés, de sorte que le pire résultat est un téléchargement à votre prochaine installation. Vos projets, leurs dossiers `node_modules` et leurs fichiers de verrouillage n'y figurent pas. Le seul dossier dans la même zone qui n'est pas un simple cache est `~/.npm/_npx`, couvert ci-dessous.

## Où chaque gestionnaire de paquets conserve-t-il son cache ?

| Gestionnaire | Chemin par défaut sous macOS | Demandez à l'outil |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

La [documentation](https://docs.npmjs.com/cli/v11/commands/npm-cache) de npm place le cache dans `~/.npm` sur les systèmes POSIX, avec les données dans un dossier nommé `_cacache`. Le [réglage du store](https://pnpm.io/settings/store) de pnpm vaut par défaut `~/Library/pnpm/store` sous macOS, sauf si `$PNPM_HOME` ou `$XDG_DATA_HOME` est défini. Si votre chemin diffère, ces variables ou un réglage `storeDir` en sont la raison. Demandez à l'outil, comme dans le tableau, au lieu de supposer.

## Comment vider le cache npm ?

Exécutez `npm cache clean --force`. La documentation de npm qualifie le vidage de « généralement inutile », parce que le cache est auto-réparateur et que les données corrompues sont supprimées et récupérées à nouveau. L'indicateur `--force` est requis parce que le cache ne doit être vidé que pour récupérer de l'espace disque.

Pour le vérifier à la place, exécutez `npm cache verify`. Il fonctionne hors ligne, supprime les données qui ne sont plus nécessaires et vérifie l'intégrité de ce qui reste. Sur l'un de nos Mac, `~/.npm/_cacache` contenait 65 Mo, de sorte que pour beaucoup de gens c'est le petit.

## Comment vider le store pnpm ?

Exécutez `pnpm store prune`. Il supprime les paquets qu'aucun projet du système n'utilise. La [documentation du store](https://pnpm.io/cli/store) de pnpm indique que l'élagage n'a aucun effet secondaire sur vos projets, et qu'un paquet qu'il a supprimé est retéléchargé quand il est nécessaire. Elle indique aussi que pnpm conserve les anciennes versions après une mise à jour, de sorte que les paquets inutilisés s'accumulent jusqu'à l'élagage.

pnpm économise du disque en [liant durement](https://pnpm.io/symlinked-node-modules-structure) chaque fichier de `node_modules` à une seule copie dans le store. Cela a deux conséquences. Le `node_modules` d'un projet prend peu d'espace supplémentaire à lui seul. Et un paquet qu'un projet lie encore n'est pas inutilisé, de sorte que l'élagage le laisse.

Sur l'un de nos Mac, le store faisait 13 Go, dans trois dossiers nommés d'après la version du store : v3 à 5,3 Go, v10 à 148 Mo et v11 à 7,7 Go. `pnpm store path` affiche celui que votre pnpm utilise maintenant. Nous n'avons trouvé aucune documentation pnpm qui explique les dossiers des anciennes versions, alors considérez les deux autres comme des restes à vérifier, pas comme prouvés sans risque par l'élagage. Ce sont des données de téléchargement comme le reste, mais la façon d'être sûr est `pnpm store path`, puis un coup d'œil à ce qui se trouve à côté.

## Comment vider le cache Yarn ?

Dans Yarn classic, `yarn cache clean` [vide le cache global](https://classic.yarnpkg.com/en/docs/cli/cache), et le prochain `yarn install` le remplit à nouveau. `yarn cache dir` affiche où il se trouve et `yarn cache list` répertorie les paquets qu'il contient. Vous pouvez aussi donner des noms de modules pour ne nettoyer que ceux-là.

Dans Yarn Berry, la commande se comporte différemment. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) supprime le cache par projet par défaut, `--mirror` supprime plutôt le miroir global, et `--all` supprime les deux. Avec `enableGlobalCache: true` par défaut, Yarn stocke les [fichiers de cache dans son dossier global](https://yarnpkg.com/configuration/yarnrc) au lieu du projet, et `globalFolder` définit où il se trouve. Exécutez `yarn install` après l'avoir nettoyé.

## Pourquoi ~/.npm/_npx est-il différent ?

Ce n'est pas un cache de téléchargement au même sens. `npx` y installe un outil et l'exécute depuis ce dossier. Les serveurs MCP qui démarrent avec `npx` en sont un exemple. Si vous supprimez le dossier pendant que l'un d'eux tourne, cet outil perd ses modules. npm a ses propres commandes pour cela : `npm cache npx ls` répertorie les entrées, `npm cache npx rm` en supprime certaines ou toutes, et `npm cache npx info` en montre une. Quittez d'abord les outils qui l'utilisent.

## Ce que LightMac fait avec ces caches

Le cache npm (`~/.npm/_cacache` et `_prebuilds`), le store pnpm et son cache de métadonnées, les installations pnpm `dlx` et le cache Yarn classic sont des caches de téléchargement que Nettoyer dans l'app prend, même utilisés récemment. La commande `clm` attend qu'ils soient inutilisés depuis 3 jours. `~/.npm/_npx` et le cache global Yarn Berry (`~/.yarn/berry/cache`) sont marqués en révision, de sorte qu'ils attendent votre choix. Tout ce que LightMac supprime va dans la Corbeille, et Annuler le remet en place. La liste se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Voir aussi : les dossiers de projet que ces caches alimentent sont sur la [page node_modules](/fr/folders/node-modules/), et les autres caches de paquets sont sur [le cache Homebrew](/fr/folders/homebrew-cache/) et [Gradle, Cargo et Maven](/fr/folders/gradle-cargo-maven-caches/). L'attente pour chacun se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- npm, [cache npm](https://docs.npmjs.com/cli/v11/commands/npm-cache). Emplacement, `clean --force`, `verify`, sous-commandes `npx`, auto-réparation.
- pnpm, [store pnpm](https://pnpm.io/cli/store) et [réglages du store](https://pnpm.io/settings/store). `store path`, `store prune`, `storeDir` par défaut.
- pnpm, [Structure node_modules en liens symboliques](https://pnpm.io/symlinked-node-modules-structure). Liens durs vers le store.
- Yarn classic, [cache yarn](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) et [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Vérifié localement : `npm cache --help`, `du -sh`.
