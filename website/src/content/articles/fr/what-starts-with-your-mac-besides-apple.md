---
title: Ce qui démarre avec votre Mac à part Apple
description: Une première minute lente est souvent des applications que vous avez demandé d'ouvrir. Voici comment distinguer un élément de connexion d'un reste, et ce que LightMac ne désactivera pas.
date: 2026-12-10
updated: 2026-12-11
---

Un Mac lent pendant la première minute, puis rapide, est souvent encore en train d'ouvrir ce que vous lui avez dit d'ouvrir. Apple conserve deux listes : les éléments qui s'ouvrent à la connexion, et les applications autorisées à travailler lorsqu'elles sont fermées. Un troisième ensemble, les agents de lancement et les démons, n'apparaît sur aucune des deux listes. Certains sont les restes d'applications que vous avez déjà supprimées.

## Comment voir ce qui s'ouvre à la connexion sur un Mac ?

Ouvrez Réglages Système, Général, [Ouverture automatique et extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).

Ouverture automatique regroupe les applications, documents, dossiers et serveurs qui s'ouvrent quand vous vous connectez. Retirez-en un en le sélectionnant. L'activité en arrière-plan des applications est l'interrupteur du travail qu'une application fait alors qu'elle n'est pas ouverte, comme vérifier les mises à jour ou synchroniser. Ce sont des travaux différents. Une application peut être absente d'Ouverture automatique et fonctionner quand même en arrière-plan.

Pour voir le Mac sans aucun d'eux, une fois, [maintenez Maj](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) pendant que vous cliquez sur Se connecter, ou maintenez Maj pendant la barre de progression du démarrage si vous ne voyez jamais la fenêtre de connexion. Relâchez Maj quand le Bureau apparaît. Cette connexion saute la liste. Elle ne la modifie pas. Si cette connexion est rapide et que la suivante est à nouveau lente, la liste est la cause. Le reste d'un Mac lent, quand le disque n'est pas le problème, se trouve dans [Pourquoi mon Mac est-il lent ?](/fr/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Pourquoi une application supprimée démarre-t-elle encore à la connexion ?

Supprimer une application ne supprime pas toujours l'auxiliaire qu'elle a enregistré. L'auxiliaire est un petit plist. Les vôtres vivent dans `~/Library/LaunchAgents`. Ceux pour tous les utilisateurs vivent dans `/Library/LaunchAgents`. Ceux qui démarrent avec la machine, en tant que système, vivent dans `/Library/LaunchDaemons`.

Un reste est le cas où le programme vers lequel ce plist pointe a disparu, et où l'application dans laquelle il se trouvait n'est pas installée. On peut encore lui demander de démarrer. Il ne peut pas faire le travail. Ce sont les premiers à désactiver, puis à supprimer avec le reste de cette application. Comment les autres fichiers de l'application survivent à la Corbeille se trouve dans [Ce qui reste après la suppression d'une application Mac](/fr/articles/what-remains-after-you-delete-a-mac-app/).

Certains plists redémarrent chaque fois qu'ils s'arrêtent (`KeepAlive`), ou sur une minuterie, ou quand un fichier change. Ceux-ci coûtent plus qu'un élément qui tourne une fois à la connexion et se termine. L'enregistrement dit lequel. Lisez-le avant de décider que l'élément est inactif.

## Ce que LightMac répertorie, et ce qu'il laisse aux Réglages Système

Démarrage avec votre Mac, dans Mon Mac, lit les trois dossiers ci-dessus et saute tout ce qui appartient à Apple. `/System/Library` n'est jamais lu. La liste est regroupée par application, les restes en premier. Chaque ligne dit ce que c'est, quand elle tourne, et le chemin de l'enregistrement.

Elle ne désactive rien, et elle ne supprime pas le plist. Le seul bouton ouvre Ouverture automatique dans les Réglages Système, qui est l'endroit où macOS vous laisse modifier la liste.

La propre liste Ouverture automatique de macOS exige un mot de passe administrateur pour être lue. LightMac ne demande jamais ce mot de passe, de sorte que cette liste est nommée comme non lue, et vous utilisez les Réglages Système pour elle. Les enregistrements que les permissions de fichier gardent fermés sont aussi nommés, et laissés de côté.

## Ce qu'il ne faut pas désactiver

Les éléments propres à Apple ne figurent pas sur la liste de LightMac, et ce ne sont pas ceux avec lesquels expérimenter. Un auxiliaire dont l'application est encore utilisée par vous, et dont vous reconnaissez le travail (une synchronisation, un outil de barre de menus que vous ouvrez chaque jour), reste. Désactivez un élément que vous ne reconnaissez pas, déconnectez-vous et reconnectez-vous, et voyez si il vous manque. Puis le suivant. Un tas d'interrupteurs basculés à la fois vous laisse incapable de dire lequel le Mac exigeait.

Si le programme a déjà disparu, désactiver l'élément ne supprime pas le plist. Supprimer ce fichier appartient au reste de l'application désinstallée, et il va dans la Corbeille, pas directement hors du disque.

## Sources

- Apple, [Ouverture automatique et extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). Ouverture automatique, et l'activité en arrière-plan des applications.
- Apple, [Ouvrir des éléments automatiquement à la connexion](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Le saut avec la touche Maj dure une seule connexion.
