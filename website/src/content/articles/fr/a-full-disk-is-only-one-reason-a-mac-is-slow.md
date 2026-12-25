---
title: Pourquoi mon Mac est-il lent ? Un disque plein n'est qu'une des raisons
description: Un Mac lent a une liste de causes, et un nettoyeur n'y figure pas. Comment distinguer un disque plein de la pression mémoire, des éléments de connexion, de Spotlight et d'une machine virtuelle.
date: 2026-12-10
updated: 2026-12-11
---

Apple nomme cinq raisons pour lesquelles un Mac fonctionne lentement. Un nettoyeur n'en fait pas partie. Trop peu d'espace sur le disque de démarrage, une application qui a besoin de plus de mémoire, une application qui ne convient pas à ce Mac, des applications laissées ouvertes, ou un problème avec le disque. Vider un cache rend de l'espace disque. L'application reconstruit le cache à la prochaine ouverture.

## Quelle vérification correspond au ralentissement

Faites une seule chose que vous pouvez répéter : ouvrez le même projet, basculez entre les mêmes applications, chargez le même fichier. Puis rapprochez ce que vous voyez du tableau.

| Ce que vous remarquez | Où regarder | Ce qu'Apple recommande de faire |
| --- | --- | --- |
| Le stockage est presque plein, et l'enregistrement ou l'installation se bloque | Réglages Système, Général, Stockage | Déplacez des fichiers vers un autre disque, ou supprimez des fichiers dont vous n'avez plus besoin |
| Le basculement entre applications saccade, et le graphique Mémoire est jaune ou rouge | Moniteur d'activité, Mémoire | Quittez une application que vous n'utilisez pas. Le rouge signifie que le Mac a besoin de plus de RAM |
| La première minute après la connexion est la partie lente | Ouverture automatique et extensions | Désactivez les éléments que vous ne voulez pas. Maintenez Maj une fois pour vous connecter sans eux |
| Spotlight indique Indexation, et les ventilateurs ou le disque restent occupés | La fenêtre Spotlight (Commande-Espace) | Laissez faire. Sur un gros disque, cela peut prendre des heures, voire des jours |
| Un programme est occupé, et Docker ou une autre machine virtuelle est ouvert | Moniteur d'activité, CPU | Quittez ce programme quand vous avez terminé |

Les lignes ci-dessous décrivent ces vérifications, avec la partie qu'un nettoyeur ne peut pas voir.

## Un disque plein ralentit-il un Mac ?

Oui, quand le disque de démarrage est presque plein. [Apple place le disque de démarrage en premier.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) S'il n'a pas assez d'espace libre, déplacez des fichiers ailleurs et supprimez ce dont vous n'avez plus besoin. Les réglages de stockage peuvent aussi proposer de conserver des fichiers dans iCloud et de pointer vers les gros fichiers. Apple ne publie pas de pourcentage qui compterait comme « suffisant ». Un disque de 256 Go et un disque de 2 To ne sont pas le même problème au même pourcentage d'occupation.

C'est le seul endroit où l'espace et la vitesse se rejoignent. [La mémoire d'échange (swap) est de l'espace sur le disque de démarrage](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) utilisé pour déplacer des données hors de la RAM et les y ramener. Un Mac qui manque à la fois de mémoire et d'espace disque n'a nulle part où mettre ces données. Libérer de la place accélère alors la machine, parce que la contrainte était le disque.

Videz la Corbeille si vous comptez sur ces octets. Jusque-là, [ils sont toujours utilisés.](https://support.apple.com/en-us/102624) Ce qu'il ne faut pas supprimer pendant que vous libérez cet espace se trouve dans [Ce qu'un nettoyeur Mac ne doit jamais supprimer](/fr/articles/what-a-mac-cleaner-must-never-delete/).

## Libérer de la RAM rend-il un Mac plus rapide ?

Non. Apple dit que la mémoire libre ne rend pas, à elle seule, un Mac plus rapide. Ouvrez le Moniteur d'activité, cliquez sur Mémoire, et lisez le graphique en bas avant tout autre chiffre. [Ce qu'Apple en dit :](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Vert : le Mac utilise sa RAM efficacement.
- Jaune : il aura peut-être à terme besoin de plus de RAM.
- Rouge : il a besoin de plus de RAM.

Le même guide dit que la mémoire libre ou inutilisée ne rend pas, à elle seule, l'ordinateur plus rapide. macOS obtient ses performances en utilisant la mémoire dont il dispose. Les fichiers en cache sont des fichiers conservés dans une mémoire autrement inutilisée pour que la réouverture d'une application soit plus rapide. Ils restent jusqu'à ce que quelque chose les écrase.

Un utilitaire qui « libère de la RAM » jette ces fichiers en cache. Le nombre augmente. Le prochain lancement paie le coût qu'Apple essayait d'éviter. Quittez l'application qui est réellement volumineuse. Si la pression reste rouge pour le travail que vous faites chaque jour, le Mac a besoin de plus de mémoire, ou de moins de travail à la fois. Sur Apple silicon, vous ne pouvez généralement pas ajouter de RAM plus tard. La page d'Apple indique de maintenir Option, d'ouvrir Informations Système, de cliquer sur Mémoire, et de lire Mémoire extensible.

L'écran Mon Mac de LightMac utilise le même signal du noyau, en trois mots. Normal : largement assez de place pour les applications ouvertes. Occupé : macOS comprime la mémoire pour suivre, et il n'y a encore rien à faire. Serré : les applications peuvent ralentir, et en fermer quelques-unes aide. Il ne vide pas la mémoire à votre place.

## Pourquoi mon Mac est-il lent juste après la connexion ?

Un Mac lent pendant la première minute, puis rapide, est souvent encore en train d'ouvrir ce que vous lui avez demandé d'ouvrir. Les éléments de connexion sont des applications, des documents, des dossiers et des serveurs. L'activité en arrière-plan des applications est la liste des applications autorisées à travailler lorsqu'elles ne sont pas ouvertes : vérifier les mises à jour, synchroniser.

Les deux listes se trouvent dans Réglages Système, Général, [Ouverture automatique et extensions.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Retirez un élément de connexion en le sélectionnant et en cliquant sur le bouton de retrait. Pour tester une connexion sans aucun d'eux, [maintenez Maj](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) pendant que vous cliquez sur Se connecter, ou maintenez Maj pendant la barre de progression du démarrage si vous ne voyez jamais la fenêtre de connexion. Relâchez Maj quand le Bureau apparaît. Ce saut vaut pour une seule connexion. Il ne modifie pas la liste. Les agents de lancement, les démons et les restes d'applications supprimées forment une liste séparée, dans [Ce qui démarre avec votre Mac à part Apple](/fr/articles/what-starts-with-your-mac-besides-apple/).

LightMac peut afficher ce qui démarre avec le Mac, y compris les restes d'applications que vous avez déjà supprimées. La liste est en lecture seule. Désactiver un élément se fait toujours dans cet écran des Réglages Système.

## L'indexation Spotlight ralentit-elle mon Mac ?

Spotlight construit un index privé sur le Mac. [La page d'Apple](https://support.apple.com/en-us/102321), mise à jour le 25 août 2026, indique que l'indexation se déroule lors de la première configuration du Mac, après une mise à jour logicielle, et à mesure que les données changent : une nouvelle application, de nouveaux courriels, de nouveaux messages. Sur beaucoup de données, cela peut prendre des heures, voire des jours. Les mises à jour ultérieures sont plus rapides. Elle se termine plus tôt quand vous n'utilisez pas le Mac, qu'il est sur secteur, et qu'il est sur Wi-Fi ou Ethernet.

Pendant ce temps, appuyez sur Commande-Espace. Une ligne d'indexation en haut de la fenêtre Spotlight signifie que c'est ce travail. Laissez faire.

Un dossier qui change toute la journée maintient l'index en cours de mise à jour, car Apple dit que l'index se met à jour à mesure que les données changent. Les sorties de build et les dossiers de dépendances sont de ce type. Ce qui revient, et ce qui ne revient pas, se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/). Le ralentissement appartient au travail qui les réécrit, pas à un cache que vous pouvez jeter.

Les premières minutes après la connexion sont faciles à mal interpréter. Howard Oakley a consigné les processus de Spotlight pendant environ 11 minutes après la connexion sur un Mac mini M4 Pro sous macOS 26.2, le 10 février 2026, et a constaté que la phase occupée se trouvait surtout sur les cœurs d'efficacité, avec les analyses XProtect quotidiennes et une sauvegarde Time Machine initiale dans la même fenêtre. [Ses notes sont ici.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) Une rafale de `mdworker` juste après votre connexion n'est pas, à elle seule, un index cassé.

## Docker ralentit-il un Mac ?

Il le peut, pendant que sa machine virtuelle fonctionne. Docker Desktop sur un Mac exécute les conteneurs dans une machine virtuelle Linux. [Ses réglages](https://docs.docker.com/desktop/settings-and-maintenance/settings/) attribuent par défaut à cette machine virtuelle la moitié de la mémoire du Mac. Le Moniteur d'activité affiche alors un seul processus pour tout l'invité. Vous ne voyez pas la base de données à l'intérieur comme sa propre ligne.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) est activé par défaut. Après qu'aucun conteneur n'a tourné pendant un certain temps (5 minutes, sauf si vous l'avez changé), Docker arrête la machine virtuelle. Docker dit que cela réduit l'utilisation CPU et mémoire de l'hôte de 2 Go ou plus. Une icône de lune sur l'icône d'état de Docker signifie que la machine virtuelle est arrêtée. Les commandes qui démarrent un conteneur la réveillent, et la première prend environ 3 à 10 secondes.

Si Resource Saver est désactivé, ou si un conteneur tourne encore, la machine virtuelle reste active et le Mac dépense cette mémoire que vous regardiez Docker ou non. Quittez Docker Desktop quand le travail est terminé. C'est la correction de vitesse. Supprimer l'image disque de Docker est un acte différent et destructeur : [la FAQ Mac de Docker](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) indique que réduire la taille maximale de l'image disque supprime l'image, et avec elle chaque conteneur et chaque image. D'autres outils signalent aussi la taille maximale de ce fichier, et non l'espace qu'il utilise. Comment ces nombres de stockage divergent est expliqué dans [Pourquoi le stockage du Mac reste plein après la suppression de fichiers](/fr/articles/why-mac-storage-numbers-disagree/).

## Nettoyer un Mac le rend-il plus rapide ?

Uniquement quand le disque était trop plein. Un nettoyage rend de l'espace disque, quand les fichiers étaient de vrais caches, de vieux journaux ou des installateurs que vous pouvez retélécharger. Il ne rend de la vitesse que dans le cas ci-dessus, où le disque de démarrage était trop plein pour travailler. Un Mac avec un disque à moitié vide et un graphique Mémoire rouge ne devient pas plus rapide parce qu'un nettoyeur a supprimé `~/Library/Caches`. Il obtient un prochain lancement plus lent des applications dont vous avez retiré les caches.

Trouvez quelle ligne du tableau correspond au Mac devant vous. Changez cette seule chose. Répétez la même tâche. Si rien n'a changé, cette ligne était la mauvaise cause.

## Sources

- Apple, [Si votre Mac fonctionne lentement](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [Afficher l'utilisation de la mémoire dans le Moniteur d'activité](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). La swap, les fichiers en cache et le graphique de pression mémoire.
- Apple, [Vérifier si votre Mac a besoin de plus de RAM](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Vert, jaune et rouge, et la note selon laquelle la mémoire libre ne signifie pas à elle seule un Mac plus rapide.
- Apple, [Libérer de l'espace de stockage sur Mac](https://support.apple.com/en-us/102624). Mis à jour le 16 octobre 2026.
- Apple, [Ouverture automatique et extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Ouvrir des éléments automatiquement à la connexion](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). Le saut avec la touche Maj.
- Apple, [À propos de l'indexation Spotlight](https://support.apple.com/en-us/102321). Mis à jour le 25 août 2026.
- Howard Oakley, [In the background: Spotlight indexing](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10 février 2026.
- Documentation Docker, [Modifier vos réglages Docker Desktop](https://docs.docker.com/desktop/settings-and-maintenance/settings/). La limite mémoire par défaut est la moitié de la mémoire de l'hôte.
- Documentation Docker, [Mode Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Documentation Docker, [FAQ pour Docker Desktop pour Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). L'image disque, et ce que réduit sa taille maximale.
