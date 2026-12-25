---
title: Ce que sont les Données système sur votre Mac, et comment les réduire
description: Les Données système sont la ligne fourre-tout sur un Mac, pas un dossier que vous pouvez vider. Voici la carte de ce qu'elle contient réellement, et quelle partie vous pouvez toucher.
date: 2026-12-10
updated: 2026-12-11
---

Les Données système sont la ligne fourre-tout, et vous les réduisez un dossier à la fois. [Apple dit que vous ne pouvez pas gérer cette catégorie comme une catégorie.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Elle contient des journaux, des caches, des fichiers de mémoire virtuelle, des polices, des plug-ins et le support des applications. Sa taille change avec l'état du Mac. Vous traitez les vrais dossiers à l'intérieur. Un nettoyeur qui coche toute la ligne à la fois ne sait pas de quel fichier il parle.

## Que sont les Données système sur un Mac ?

[L'article d'Apple sur le stockage](https://support.apple.com/en-us/102624) appelle Données système, parfois étiquetées Autre, l'espace utilisé par les fichiers Apple et tiers qui ne rentrent pas dans Applications, Documents, Photos ou les autres lignes nommées. La catégorie est une mesure. Ce n'est pas un dossier du Finder portant ce nom.

L'écran Mon Mac de LightMac, Qu'est-ce que les Données système ?, mesure les dossiers ci-dessous sur ce Mac. Il ne supprime rien. Le nettoyage en un clic ne prend toujours que les éléments junk, cold et idle, chacun avec un chemin.

| Ce qui a atterri dans la ligne | Qui doit y toucher | Où se trouve le détail |
| --- | --- | --- |
| Caches et journaux | Vous, après avoir su que l'application les reconstruit | Ci-dessous, et la page développeur pour les dossiers de build |
| La Corbeille, l'espace libérable, les instantanés locaux | Surtout macOS. Vous videz la Corbeille vous-même | [Pourquoi le stockage du Mac reste plein après la suppression de fichiers](/fr/articles/why-mac-storage-numbers-disagree/) |
| Sauvegardes iPhone et iPad | Vous, depuis la liste de sauvegarde du Finder, pas par nom de dossier | Ci-dessous |
| Docker, Xcode, simulateurs, dossiers de paquets | Vous, en sachant ce qui revient | [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/) |
| Fichiers de support d'applications déjà supprimées | Vous, mis en correspondance par identifiant du bundle | [Ce qui reste après la suppression d'une application Mac](/fr/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, swap, dossiers personnels d'autres utilisateurs | Laissez-les | Ci-dessous |

## Est-il sûr de supprimer les caches et les journaux ?

Oui pour `~/Library/Caches` et `~/Library/Logs`. Non pour Application Support. `~/Library/Caches` et `~/Library/Logs` sont le contenu ordinaire de cette ligne. Une application est censée survivre à la perte d'un cache. Le prochain lancement est plus lent pendant sa reconstruction. Cet échange est de l'espace disque contre une attente, et cela ne rend pas le Mac plus rapide. Quand un Mac lent et un disque plein sont des problèmes différents se trouve dans [Pourquoi mon Mac est-il lent ?](/fr/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support est rangé dans la même ligne vague et n'est pas un cache. Une base de données à l'intérieur peut être la seule copie de vos courriels, de vos discussions ou d'une bibliothèque. Ceux-ci restent. La liste se trouve dans [Ce qu'un nettoyeur Mac ne doit jamais supprimer](/fr/articles/what-a-mac-cleaner-must-never-delete/).

## Instantanés, Corbeille, et espace à la fois libre et utilisé

Trois choses gonflent cette ligne sans être un tas de fichiers indésirables que vous pouvez faire glisser dehors.

Les fichiers dans la Corbeille comptent toujours jusqu'à ce que vous la vidiez. Les instantanés locaux Time Machine sont comptés comme stockage disponible, et Apple les supprime quand ils vieillissent ou quand quelque chose a besoin de la place. L'espace libérable peut apparaître à la fois comme utilisé et comme disponible. Les mêmes octets, deux réponses.

Rien de tout cela n'est corrigé en supprimant un dossier nommé Données système, parce qu'il n'y en a pas. Les nombres séparés, et la façon propre à Apple de supprimer les instantanés locaux, se trouvent dans [Pourquoi le stockage du Mac reste plein après la suppression de fichiers](/fr/articles/why-mac-storage-numbers-disagree/).

## Comment supprimer d'anciennes sauvegardes iPhone sur un Mac ?

Le Finder stocke les sauvegardes dans `~/Library/Application Support/MobileSync/Backup/`. [La page d'Apple](https://support.apple.com/en-us/108809), mise à jour le 20 octobre 2026, vous indique d'ouvrir ce dossier depuis Aller > Aller au dossier. Chaque sauvegarde est un répertoire nommé avec un long identifiant, pas le nom du téléphone. C'est pourquoi vous ne le choisissez pas dans le Finder pour le jeter.

Connectez l'appareil, sélectionnez-le dans la barre latérale du Finder, ouvrez Général, et cliquez sur Gérer les sauvegardes. La liste affiche l'appareil et la date. Supprimez, ou archivez si vous voulez empêcher le remplacement de cette sauvegarde. Apple dit qu'une sauvegarde supprimée ne peut pas être récupérée. La supprimer ne retire rien du téléphone lui-même.

Une sauvegarde d'un téléphone que vous n'avez plus, et dont les données vivent sur le téléphone que vous utilisez maintenant, est celle qui utilise cette ligne pour rien. La sauvegarde la plus récente d'un téléphone que vous utilisez encore est celle que vous gardez, sauf si iCloud a déjà une copie actuelle.

## Docker, Xcode et les applications supprimées

DerivedData, les symboles d'appareils, les runtimes de simulateur, `node_modules` et l'image disque de Docker sont assez gros pour dominer les Données système sur un Mac de développeur. Ce ne sont pas un seul type de fichier. Certains se reconstruisent à la prochaine compilation. Les archives, les volumes Docker et un projet sans fichier de verrouillage ne le font pas. Cette répartition est [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

Les fichiers de support, les auxiliaires de connexion et un enregistrement Homebrew peuvent subsister ici après que l'application elle-même est dans la Corbeille. Mettez-les en correspondance par identifiant du bundle, et laissez un dossier qu'une autre application installée utilise encore. Cette vérification est [Ce qui reste après la suppression d'une application Mac](/fr/articles/what-remains-after-you-delete-a-mac-app/).

## Ce que vous laissez de côté

`/System` est macOS. La swap et l'image de veille sont les fichiers de mémoire virtuelle qu'Apple inclut dans cette catégorie. Ils existent parce que le Mac fonctionne. Les supprimer n'est pas un nettoyage, et un nettoyeur qui les propose vise la mauvaise chose.

Les dossiers personnels des autres utilisateurs sont leurs fichiers. Les polices que vous avez installées volontairement sont les vôtres. Un plug-in qu'une application que vous utilisez encore charge au lancement est celui de cette application, même si la barre de stockage l'a rangé sous Données système.

## Pourquoi les Données système ont-elles grandi après une mise à jour macOS ?

Des gens signalent un bond des Données système juste après une mise à jour, dans des fils Apple Community comme [700 Go après la mise à niveau Tahoe 26.2](https://discussions.apple.com/thread/256239409) et [150 Go](https://discussions.apple.com/thread/256265577). Deux choses documentées par Apple se produisent à ce moment. Time Machine [prend un instantané local avant une mise à jour macOS](https://support.apple.com/en-us/102154), et il reste sur le disque jusqu'à ce que Time Machine le supprime. Spotlight [s'indexe à nouveau après une mise à jour logicielle](https://support.apple.com/en-us/102321), ce qui, sur beaucoup de données, peut prendre des heures ou des jours. Apple ne dit que ni l'un ni l'autre ne rend compte d'un bond de cette taille.

Laissez le Mac une journée sur secteur et relisez la barre. Si elle est toujours volumineuse, `tmutil listlocalsnapshots /` montre si des instantanés sont présents. Il ne fait que lire. Les étapes d'Apple pour les supprimer se trouvent dans [Pourquoi le stockage du Mac reste plein après la suppression de fichiers](/fr/articles/why-mac-storage-numbers-disagree/).

## Pourquoi le nombre change quand vous n'avez rien supprimé

Apple dit que la catégorie varie avec l'état actuel du Mac. Un redémarrage supprime les fichiers temporaires. [Démarrer en mode sans échec](https://support.apple.com/en-us/102624) efface certains caches système, qui sont recréés à mesure que vous travaillez. Les instantanés vieillissent d'eux-mêmes. La barre peut rétrécir sans aucun nettoyeur impliqué, et elle peut regrossir le même jour parce qu'une application a reconstruit un cache ou que Time Machine a pris un autre instantané.

Si le nombre est grand, ouvrez la ligne qui correspond au tableau. Changez cette seule chose. Relisez la barre après qu'elle a eu le temps de recompter. Le recomptage n'est pas instantané, et un deuxième passage sur « Données système » comme un seul bouton ne le rendra pas tel.

## Sources

- Apple, [Modifier les réglages de stockage sur Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Les Données système ne peuvent pas être gérées comme une catégorie. Elles incluent les journaux, les caches, les fichiers de mémoire virtuelle, les polices, le support des applications et les plug-ins, et elles changent avec l'état du Mac.
- Apple, [Libérer de l'espace de stockage sur Mac](https://support.apple.com/en-us/102624). Mis à jour le 16 octobre 2026. Les Données système (ou Autre) sont tout ce qui n'appartient pas à une catégorie plus précise. Le mode sans échec efface certains caches système.
- Apple, [À propos des instantanés locaux Time Machine](https://support.apple.com/en-us/102154). Mis à jour le 6 juillet 2026. Un instantané est pris avant une mise à jour macOS.
- Apple, [À propos de l'indexation Spotlight](https://support.apple.com/en-us/102321). Mis à jour le 25 août 2026. L'indexation reprend après une mise à jour logicielle.
- Apple Community, [Données système 700 Go après la mise à niveau Tahoe 26.2](https://discussions.apple.com/thread/256239409) et [Comment corriger les Données système occupant 150 Go ?](https://discussions.apple.com/thread/256265577). Des récits individuels, pas une enquête.
- Apple, [Localiser et gérer les sauvegardes de votre iPhone, iPad et iPod touch](https://support.apple.com/en-us/108809). Mis à jour le 20 octobre 2026. Le chemin MobileSync, et la suppression d'une sauvegarde depuis le Finder. Une sauvegarde supprimée ne peut pas être récupérée.
