---
title: "Puis-je supprimer le cache Homebrew ? brew cleanup et où il se trouve"
description: Oui. ~/Library/Caches/Homebrew ne contient que des téléchargements. Exécutez brew cleanup, ajoutez --prune=all pour le vider, et utilisez -n d'abord pour voir ce qui partirait.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Oui. Il contient des bouteilles, casks et métadonnées téléchargés. Les logiciels installés vivent ailleurs.
comesBack: Un téléchargement, la prochaine fois que vous réinstallerez ou mettrez à niveau un paquet dont le fichier a été supprimé.
lightmac: Nettoyer dans l'app prend les téléchargements Homebrew (downloads et Cask), même récents.
measured: 2.7 GB dans ~/Library/Caches/Homebrew, dont 2.3 GB de téléchargements, sur l'un de nos Mac en décembre 2026
---

Oui, vous pouvez supprimer le cache Homebrew. `~/Library/Caches/Homebrew` contient les fichiers que Homebrew a téléchargés, de sorte que les supprimer coûte un téléchargement si vous réinstallez ce paquet plus tard. Vos formules et casks installés se trouvent dans le préfixe de Homebrew, pas dans ce dossier. La façon la plus sûre de le vider est le propre `brew cleanup` de Homebrew.

## Où se trouve le cache Homebrew ?

Demandez à Homebrew :

```
brew --cache
```

Sur macOS, le défaut est `~/Library/Caches/Homebrew`. Le [manpage Homebrew](https://docs.brew.sh/Manpage) indique que `$HOMEBREW_CACHE` le définit (« Utilisez ce répertoire comme cache de téléchargement »), de sorte qu'une réponse différente signifie que cette variable est définie. Sur l'un de nos Mac, le dossier faisait 2,7 Go, et 2,3 Go se trouvaient dans `downloads`.

## Que supprime brew cleanup ?

Selon `brew help cleanup`, il supprime les fichiers de verrouillage obsolètes et les téléchargements périmés pour toutes les formules et casks, et les anciennes versions des formules installées. Avec des noms ensuite, il ne le fait que pour ces paquets. Il supprime aussi les téléchargements de plus de 120 jours. Vous pouvez changer cette limite avec `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`.

Le simple `brew cleanup` est volontairement prudent. Un téléchargement récent, ou pour la version que vous avez installée, peut rester.

## Comment libérer le plus d'espace ?

Utilisez les options, dans cet ordre :

| Commande | Ce qu'elle fait |
| --- | --- |
| `brew cleanup -n` | Simulation. Montre ce qui serait supprimé, ne supprime rien. |
| `brew cleanup` | Le nettoyage standard décrit ci-dessus. |
| `brew cleanup --prune=all` | Supprime tous les fichiers de cache. `--prune=<days>` supprime ceux plus vieux que ce nombre de jours. |
| `brew cleanup -s` | Frotte le cache, y compris les téléchargements pour les dernières versions. Les téléchargements pour les formules et casks installés sont toujours conservés. |
| `brew cleanup --prune-prefix` | Élague seulement les liens symboliques et dossiers du préfixe et ne supprime aucun autre fichier. |

Exécutez `brew cleanup -n` d'abord. Le `-n` est l'abréviation de `--dry-run`, et c'est la seule commande ici qui ne peut rien vous coûter.

Si vous voulez le dossier entièrement disparu, le même texte d'aide donne `rm -rf "$(brew --cache)"`. Cela saute la Corbeille, et les commandes simples ci-dessus font le travail avec moins de risque.

## Homebrew nettoie-t-il tout seul ?

En partie. Après `brew install`, `brew upgrade` et `brew reinstall`, Homebrew exécute un nettoyage pour les paquets qu'il a touchés, sauf si `$HOMEBREW_NO_INSTALL_CLEANUP` est défini. Un nettoyage complet s'exécute aussi après le nombre de jours de `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, qui vaut 30 par défaut. Parce que ces exécutions sont liées aux installations et mises à niveau, un Mac où vous utilisez rarement `brew` conserve de vieux téléchargements longtemps. C'est ainsi qu'un cache atteint quelques gigaoctets.

## Que se passe-t-il si je le supprime et réinstalle ?

Rien ne casse. Homebrew retélécharge le fichier bouteille ou cask. Vous payez le temps de téléchargement.

## Ce que LightMac fait avec le cache Homebrew

LightMac traite `~/Library/Caches/Homebrew/downloads` et le dossier `Cask` comme des téléchargements que l'on peut récupérer à nouveau, et Nettoyer dans l'app les prend, même utilisés récemment. La commande `clm` attend qu'ils soient inutilisés depuis 3 jours. Tout ce qu'il supprime va dans la Corbeille, et Annuler le remet en place. Le nettoyage n'exécute jamais `brew install`, `uninstall` ou `upgrade`. Ce qu'il peut nettoyer se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Les autres caches de paquets sont sur leurs propres pages : [npm, pnpm et Yarn](/fr/folders/npm-pnpm-yarn-caches/) et [Gradle, Cargo et Maven](/fr/folders/gradle-cargo-maven-caches/). L'attente pour chacun se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). Options de `brew cleanup`, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Vérifié localement : `brew help cleanup`, `brew --cache`, `du -sh`.
