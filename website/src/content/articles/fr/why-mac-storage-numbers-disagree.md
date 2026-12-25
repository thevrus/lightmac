---
title: Pourquoi le stockage du Mac reste plein après la suppression de fichiers
description: La Corbeille, l'espace libérable et une image disque clairsemée changent chacun ce que signifie « libre ». Voici quel nombre de stockage du Mac vous pouvez réellement libérer aujourd'hui.
date: 2026-12-10
updated: 2026-12-11
---

Le stockage peut appeler trois choses différentes « utilisé ». Une seule est de l'espace que vous pouvez libérer aujourd'hui. La Corbeille conserve toujours ses fichiers. L'espace libérable est compté comme disponible et comme utilisé. Une image disque clairsemée peut sembler aussi grosse que sa limite tout en utilisant beaucoup moins. Lisez-les séparément.

## Pourquoi la suppression de fichiers n'a-t-elle libéré aucun espace ?

Déplacer un fichier dans la Corbeille ne libère pas le disque. [Apple dit que l'espace revient quand vous videz la Corbeille.](https://support.apple.com/en-us/102624) Jusque-là, le Stockage a raison de continuer à compter ces fichiers, et un nettoyage qui s'est arrêté à la Corbeille n'a pas terminé le travail que le nombre à l'écran laisse entendre.

Regardez dans la Corbeille avant de la vider. L'intérêt de cette attente est que vous pouvez remettre un fichier en place. LightMac y met ce qu'il supprime, de sorte que « libéré » dans l'application est de l'espace qui revient quand la Corbeille est vidée, pas quand le nettoyage se termine. Au bout de 7 jours, LightMac supprime ce que Nettoyer a déplacé, sauf si vous désactivez cela dans les Réglages.

## Pourquoi un installateur dit-il que le disque est plein alors que le Finder montre de la place ?

[Apple distingue deux mots que les gens traitent comme un seul.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) L'espace libre est physiquement ouvert. L'espace disponible est l'espace libre plus les caches libérables. Les mêmes octets peuvent être à la fois disponibles et utilisés.

C'est pourquoi le Finder peut sembler spacieux alors qu'un installateur dit que le disque est plein. L'installateur a demandé de l'espace physiquement libre. Le Stockage a répondu avec l'espace disponible, libérable inclus. Aucun des deux nombres n'est un bogue. Ce sont des réponses à des questions différentes.

Vous ne videz pas « libérable » comme un dossier. macOS le laisse tomber quand un téléchargement, une copie ou une installation a besoin de la place. Le chasser avec un nettoyeur, comme s'il s'agissait d'un tas de fichiers indésirables avec un chemin, est la façon dont les gens finissent par supprimer quelque chose qui n'a jamais été un cache. Ce qu'il ne faut pas toucher pendant que vous libérez de la vraie place se trouve dans [Ce qu'un nettoyeur Mac ne doit jamais supprimer](/fr/articles/what-a-mac-cleaner-must-never-delete/).

## Comment supprimer les instantanés locaux Time Machine ?

Time Machine conserve des instantanés locaux sur le Mac pour que vous puissiez restaurer un fichier quand le disque de sauvegarde est débranché. [La page d'Apple](https://support.apple.com/en-us/102154), mise à jour le 6 juillet 2026, indique que le disque de démarrage reçoit un instantané environ toutes les heures, conservé 24 heures, plus un instantané de la dernière sauvegarde réussie jusqu'à ce que de la place soit nécessaire, plus un pris avant une mise à jour macOS.

La même page indique que votre Mac compte l'espace des instantanés comme stockage disponible. Les instantanés ne sont pas censés bloquer un téléchargement, une copie ou une installation. Time Machine les supprime à mesure qu'ils vieillissent, et quand autre chose a besoin de la place. Sur un disque avec largement assez d'espace libre, ils ont le droit de rester.

Si vous les voulez partis maintenant, les étapes propres à Apple n'utilisent pas le Terminal. Ouvrez les réglages Time Machine (Réglages Système, Général, Time Machine sur macOS Ventura et ultérieur). Cliquez sur Options, choisissez Manuellement dans Fréquence de sauvegarde, et cliquez sur OK. Attendez quelques minutes. Réactivez le calendrier. Time Machine se souvient toujours des disques de sauvegarde.

Vous pouvez d'abord regarder. Dans Utilitaire de disque, choisissez Affichage, puis Afficher les instantanés APFS, et sélectionnez le volume de démarrage. Le tableau a une colonne Type. Un instantané Time Machine et un instantané système ne sont pas la même ligne. Cet article ne donnera pas de commande qui supprime chaque instantané du disque. Les répertorier suffit à voir s'il en existe :

```
tmutil listlocalsnapshots /
```

Cette commande ne fait que lire.

## Pourquoi Docker.raw est-il si gros ?

Docker Desktop conserve les conteneurs et images Linux dans une image disque sur le Mac. [La FAQ Mac de Docker](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) indique que d'autres outils peuvent afficher la taille maximale de ce fichier, et non l'espace qu'il utilise. Réglages, Ressources, Avancé montre les deux chiffres : le plafond, et ce que l'image consomme réellement.

Le Finder est souvent l'outil qui affiche le plafond. Un fichier qui semble énorme là peut n'utiliser qu'une fraction de cela. Le supprimer dans le Finder jette la machine Linux : images, conteneurs et volumes. Réduire la taille maximale fait la même chose. Docker dit que l'image actuelle est supprimée, et que tout ce qu'elle contient part avec elle.

Pour voir ce qui est réellement récupérable, demandez à Docker, depuis une fenêtre Terminal normale :

```
docker system df
```

`docker system prune` supprime les conteneurs arrêtés, les réseaux inutilisés, les images pendantes et le cache de build. Il demande d'abord. Il ne supprime pas les volumes, sauf si vous ajoutez un indicateur que cet article n'ajoutera pas, parce que les volumes contiennent des bases de données et d'autres données que vous vouliez conserver. Quitter Docker quand vous avez terminé est la question de vitesse, couverte dans [Pourquoi mon Mac est-il lent ?](/fr/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Sur quel nombre agir

| Ce que vous regardez | Ce qu'il inclut | Ce que vous pouvez faire aujourd'hui |
| --- | --- | --- |
| Stockage, après un nettoyage qui a utilisé la Corbeille | Des fichiers encore assis dans la Corbeille | Ouvrez la Corbeille, vérifiez-la, videz-la |
| Espace disponible, supérieur à l'espace libre | Espace libre plus caches libérables et instantanés locaux | Laissez macOS abandonner cet espace quand quelque chose en a besoin |
| Un fichier énorme dans le Finder, une image disque Docker | La taille maximale de l'image, qui peut être très supérieure aux octets utilisés | Lisez la taille réelle dans les réglages Docker. Élaguez dans Docker |

Si le disque de démarrage est vraiment plein, et que le Mac est lent à cause de cela, c'est un problème différent d'un nombre qui semble seulement plein. Les vérifications pour un Mac lent se trouvent dans l'article lié ci-dessus.

## Sources

- Apple, [Libérer de l'espace de stockage sur Mac](https://support.apple.com/en-us/102624). Mis à jour le 16 octobre 2026. La Corbeille conserve les octets jusqu'à ce que vous la vidiez.
- Apple, [Trouver et supprimer des fichiers sur votre Mac](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Espace libre et espace disponible.
- Apple, [À propos des instantanés locaux Time Machine](https://support.apple.com/en-us/102154). Mis à jour le 6 juillet 2026. Combien de temps les instantanés durent, et comment Apple dit de les supprimer.
- Apple, [Afficher les instantanés APFS dans Utilitaire de disque](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Documentation Docker, [FAQ pour Docker Desktop pour Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Taille maximale contre espace consommé, et ce que la réduction de la limite supprime.
