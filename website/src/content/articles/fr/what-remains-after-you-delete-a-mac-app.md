---
title: Ce qui reste après la suppression d'une application Mac
description: Faire glisser une application Mac dans la Corbeille supprime l'application. Les préférences, les fichiers de support, les éléments de connexion et un enregistrement Homebrew peuvent rester. Voici quoi vérifier d'abord.
date: 2026-12-10
updated: 2026-12-24
---

Faire glisser une application Mac dans la Corbeille supprime l'application. [Apple dit](https://support.apple.com/en-us/102610) qu'un désinstallateur fourni avec l'application est préférable, parce qu'il peut aussi supprimer les éléments de connexion et les fichiers stockés ailleurs. Sans lui, les préférences, les fichiers de support et parfois un enregistrement du gestionnaire de paquets restent. Un dossier qui partage seulement le nom de l'application peut appartenir à une autre application.

## Faire glisser une application dans la Corbeille la désinstalle-t-elle ?

Quittez d'abord l'application. Si elle a fourni un désinstallateur, ou une commande de désinstallation à l'intérieur de l'application, [la page d'Apple](https://support.apple.com/en-us/102610) (mise à jour le 8 juin 2026) indique de l'utiliser. C'est le chemin qui connaît les éléments de connexion, les extensions et les données conservées hors de l'application.

S'il n'y a pas de désinstallateur, faites glisser l'application dans la Corbeille, ou choisissez Fichier > Déplacer dans la Corbeille. Cela supprime l'application. Cela ne supprime pas les documents que vous avez créés avec elle, et cela n'annule pas un abonnement acheté à l'intérieur. L'espace disque revient quand vous videz la Corbeille, ce qui est une étape séparée. Vous pouvez encore remettre l'application en place jusque-là.

Les applications dont macOS a besoin, y compris Mail, Musique et les autres qu'Apple énumère, ne peuvent pas être supprimées ainsi. Ni rien dans le dossier Système.

## Où les applications Mac laissent-elles des fichiers ?

macOS attend d'une application qu'elle conserve ses fichiers de travail hors de l'application elle-même, sous `~/Library`. Après la disparition de l'application, ces dossiers sont toujours là :

| Dossier | Ce qu'il contient habituellement | Avant de le supprimer |
| --- | --- | --- |
| `Caches` | Des fichiers que l'application peut reconstruire | Raisonnable une fois sûr de ne pas réinstaller demain |
| `Preferences` | Un `.plist` nommé avec l'identifiant du bundle de l'application | Vos réglages. Leur disparition signifie que la prochaine installation repart à zéro |
| `Application Support` | Des bases de données, des téléchargements, et parfois la seule copie de votre travail | Ouvrez-le. Ne supprimez pas le dossier parce que le nom semble juste |
| `Containers` | Les fichiers privés d'une application en bac à sable | Faites correspondre l'identifiant du bundle, pas un nom court |
| `Group Containers` | Des fichiers partagés par plusieurs applications d'un même développeur | Laissez-le si vous utilisez encore l'une de ces applications |
| `LaunchAgents` | Un auxiliaire qui peut encore démarrer à la connexion | L'application a disparu. L'auxiliaire peut-être pas |
| `Logs`, Saved Application State | De petits fichiers de diagnostic et des positions de fenêtres | Faible enjeu. Nommez quand même le fichier avant son déplacement |

L'identifiant du bundle est le nom fiable. Celui de Spotify est `com.spotify.client`, pas « Spotify ». Une recherche du nom court trouvera aussi des dossiers qui contiennent seulement ces lettres.

## Un nom court prend la mauvaise application

macOS ne conserve pas de liste des fichiers appartenant à chaque application. Les outils de correspondance comparent les noms et les identifiants de bundle, et cette comparaison échoue de manières ordinaires.

Dans un [fil du 18 décembre 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) sur quel désinstallateur supprime le plus, quelqu'un a écrit que supprimer Zed, l'éditeur, avait aussi pris des fichiers pour Zen, le navigateur. Les noms diffèrent d'une lettre. Plus de correspondances signifie plus de chances de prendre un voisin.

LightMac conserve un indice de confiance sur chaque reste et retient un fichier quand une autre application installée l'utilise encore. Un fichier partagé est affiché. Il n'est pas coché. Un conteneur de groupe dont une deuxième application du même développeur a encore besoin est de ce type.

## Pourquoi Homebrew répertorie-t-il encore une application que j'ai supprimée ?

Si vous avez installé l'application avec Homebrew, la faire glisser dans la Corbeille laisse l'enregistrement propre à Homebrew, habituellement sous `Caskroom`. Tant que ce dossier subsiste, `brew list --cask` affiche toujours l'application, et un lien dans le dossier bin peut pointer vers un fichier qui n'est plus là.

Cet enregistrement n'appartient dans la Corbeille avec l'application que lorsqu'il ne concerne que cette application. Si le cask a aussi installé une application que vous utilisez encore, l'enregistrement reste. LightMac suit cette répartition. Il propose le dossier Caskroom quand le reçu, les liens et le chemin de l'application nomment tous cette application et rien d'autre, et il retient le dossier quand une application sœur est encore installée. Il n'exécute pas `brew uninstall --zap`. Cette commande supprime définitivement, au-delà de la Corbeille, et au-delà des fichiers retenus parce qu'une autre application en avait encore besoin.

`brew list --cask` ne fait que lire. C'est la vérification, pas le nettoyage.

## Quoi vérifier sur une ligne

Quatre questions, dans l'ordre.

Le chemin nomme l'identifiant du bundle de cette application, ou un dossier qui n'est clairement que le sien. Un nom court, ou `Contents`, ne suffit pas.

Aucune autre application installée n'utilise le dossier. Les conteneurs de groupe et une deuxième application du même installateur échouent à celle-ci.

Le fichier n'est pas votre travail portant le nom de l'application. Une base de données dans Application Support peut être la seule copie d'une bibliothèque. Ce cas est couvert dans [Ce qu'un nettoyeur Mac ne doit jamais supprimer](/fr/articles/what-a-mac-cleaner-must-never-delete/).

Il va dans la Corbeille, pas directement hors du disque. Vous videz la Corbeille plus tard, après le lancement des autres applications.

Les éléments de connexion laissés derrière sont les mêmes restes dans une autre liste. Comment voir ce qui démarre encore avec le Mac se trouve dans [Ce qui démarre avec votre Mac à part Apple](/fr/articles/what-starts-with-your-mac-besides-apple/).

## Sources

- Apple, [Supprimer ou désinstaller des applications sur Mac](https://support.apple.com/en-us/102610). Mis à jour le 8 juin 2026. Utilisez le désinstallateur propre à l'application quand elle en a un. Faire glisser dans la Corbeille ne supprime pas les documents que vous avez créés, ni n'annule un abonnement.
- r/macapps, [quel désinstallateur supprime le plus de fichiers, 18 décembre 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Supprimer Zed a aussi pris Zen.
