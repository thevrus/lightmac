---
title: "Puis-je supprimer node_modules dans d'anciens projets ? Vérifiez d'abord le fichier de verrouillage"
description: Oui, si le projet a un fichier de verrouillage. npm ci ou votre gestionnaire de paquets réinstalle le même arbre. Sans fichier de verrouillage, rien ne peut le restaurer exactement.
date: 2026-12-18
path: <project>/node_modules
safe: Oui quand un fichier de verrouillage se trouve à côté. Sans fichier de verrouillage, les mêmes versions ne peuvent pas être restaurées, alors laissez-le.
comesBack: À la prochaine installation, depuis le fichier de verrouillage. Cela a besoin du réseau, sauf si le cache du gestionnaire de paquets contient les paquets.
lightmac: Répertorié sur son propre écran. Le nettoyage en un clic ne le prend que lorsqu'aucun fichier du projet n'a changé depuis 90 jours, que rien n'a le projet ouvert, et qu'un fichier de verrouillage peut le recréer.
---

Oui, vous pouvez supprimer `node_modules` dans un projet que vous n'avez pas touché depuis un moment, tant qu'un fichier de verrouillage se trouve à côté. Le dossier contient les dépendances installées d'un projet. Le fichier de verrouillage enregistre exactement quelles versions c'étaient. Avec à la fois `package.json` et le fichier de verrouillage, une installation reconstruit le même arbre. Sans le fichier de verrouillage, elle ne le peut pas.

## Est-il sûr de supprimer node_modules ?

C'est sûr quand le projet a `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` ou `yarn.lock`. Vos sources ne se trouvent pas dans `node_modules`. Vérifiez d'abord trois choses :

1. Le fichier de verrouillage existe et se trouve dans le dossier du projet, pas seulement dans un dossier parent.
2. Vous n'avez pas modifié de fichiers à l'intérieur de `node_modules`. Un correctif fait là à la main est perdu.
3. Le fichier de verrouillage n'a aucun changement non validé. Si c'est le cas, la prochaine installation peut ne pas correspondre à l'arbre que vous supprimez.

## Comment récupérer node_modules ?

Avec npm, exécutez `npm ci`. Sa [documentation](https://docs.npmjs.com/cli/v11/commands/npm-ci) indique qu'il a besoin d'un `package-lock.json` ou `npm-shrinkwrap.json` existant, supprime un `node_modules` déjà présent, et sort avec une erreur si le fichier de verrouillage et `package.json` divergent, au lieu de réécrire le fichier de verrouillage. pnpm et Yarn lisent leurs propres fichiers de verrouillage et installent à partir d'eux de la même façon.

Les paquets viennent du cache de téléchargement du gestionnaire quand ils y sont, et du réseau quand ils n'y sont pas. Si vous avez aussi vidé ce cache, la première installation est un téléchargement complet. Les deux dossiers se trouvent sur [la page des caches npm, pnpm et Yarn](/fr/folders/npm-pnpm-yarn-caches/).

## Comment trouver les dossiers node_modules sur mon Mac ?

Cette commande ne fait que lire. Elle répertorie chaque dossier `node_modules` sous un répertoire sans entrer à l'intérieur :

```
find ~/Developer -name node_modules -type d -prune
```

Remplacez `~/Developer` par l'endroit où vivent vos projets. Pour voir les tailles, envoyez la liste à `du` :

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Analyser tout votre dossier personnel de cette façon est lent. Commencez par le dossier où vous conservez du code.

## Pourquoi de nombreux dossiers node_modules s'additionnent-ils à moins que leurs tailles ?

Avec pnpm, les fichiers de `node_modules` sont des liens durs vers une seule copie dans le store. La [documentation](https://pnpm.io/symlinked-node-modules-structure) de pnpm indique que chaque fichier de chaque paquet à l'intérieur de `node_modules` est un lien dur vers le store adressable par contenu, et que les liens symboliques ne font que construire le graphe de dépendances. Deux projets avec le même paquet partagent les blocs disque. De sorte que supprimer le `node_modules` d'un projet pnpm libère peu, et les nombres d'un répertoriage peuvent s'additionner à plus que ce que vous récupérez.

npm et Yarn classic copient des fichiers, de sorte que le dossier de chaque projet prend son propre espace. C'est pourquoi les anciens projets npm sont les volumineux.

| Cas | Le supprimer ? | Ce qui revient |
| --- | --- | --- |
| Fichier de verrouillage, aucun changement local | Oui | Les mêmes versions, à la prochaine installation |
| Aucun fichier de verrouillage | Laissez-le | Une nouvelle installation peut choisir des versions plus récentes |
| Fichier de verrouillage avec des changements non validés | Regardez d'abord | Ce que dit le fichier de verrouillage modifié |
| Projet pnpm | Libère peu | Des liens vers le store, de retour en quelques secondes |

## Ce que LightMac fait avec node_modules

LightMac répertorie les dossiers de dépendances sur leur propre écran, avec leur propre bouton. Le nettoyage en un clic ne prend les dossiers d'un projet que lorsque tout ceci est vrai : aucun fichier du projet n'a changé depuis 90 jours, rien n'a le projet ouvert (un éditeur, un terminal, un `node` en cours d'exécution), un fichier de verrouillage peut les recréer, et rien de ce qui est à vous ne se trouve à l'intérieur. Un projet sans fichier de verrouillage n'est jamais proposé, et celui dont le fichier de verrouillage a des changements non validés est laissé pour vous. Supprimer des dépendances ne touche jamais à vos sources. Ce que LightMac supprime va dans la Corbeille, et Annuler le remet en place. Voir [Ce que LightMac nettoie](/fr/safety/).

Les caches propres aux gestionnaires de paquets sont séparés, et vidés séparément : [caches npm, pnpm et Yarn](/fr/folders/npm-pnpm-yarn-caches/). Un autre cache qui se remplit pendant que vous travaillez est [celui de Homebrew](/fr/folders/homebrew-cache/). L'attente pour chacun se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Exige un fichier de verrouillage, supprime le `node_modules` existant, erreur en cas de divergence.
- pnpm, [Structure node_modules en liens symboliques](https://pnpm.io/symlinked-node-modules-structure). Les fichiers sont des liens durs vers le store.
