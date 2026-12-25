---
title: Ce qu'un nettoyeur Mac ne doit jamais supprimer
description: Un nettoyeur Mac doit nommer chaque fichier, dire qui en est le propriétaire, et le déplacer dans la Corbeille. Les photos, les clés, les courriels et une base de données déguisée en cache restent.
date: 2026-12-10
updated: 2026-12-24
---

Les photos, les courriels, les clés et les coffres de mots de passe ne sont pas des fichiers indésirables. Un dossier appelé Cache n'est pas un cache quand il contient une base de données. Le test est ennuyeux : le nettoyeur doit nommer le fichier et dire qui en est le propriétaire. Un chiffre en gigaoctets sans chemin à côté n'est pas une raison de supprimer quoi que ce soit. Les fichiers supprimés vont dans la Corbeille.

## Les fichiers qu'un nettoyeur doit refuser

Le guide de stockage d'Apple lui-même trace la ligne. Les Données système sont une ligne fourre-tout : journaux, caches, fichiers de mémoire virtuelle, polices, fichiers de support d'applications, plug-ins. [Vous ne pouvez pas gérer cette catégorie.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Vous gérez vos propres fichiers dans le Finder, ou dans l'application qui les a créés. Un nettoyeur qui propose « Données système » comme un bloc unique coché a déjà franchi cette ligne, parce qu'il ne peut pas vous dire de quel fichier il parle. La carte de cette ligne se trouve dans [Ce que sont les Données système sur votre Mac, et comment les réduire](/fr/articles/what-system-data-on-your-mac-is-made-of/).

La Corbeille relève d'une autre règle, tirée de l'article d'Apple sur le stockage plutôt que du paragraphe sur les Données système. Y déplacer un fichier [ne libère pas l'espace](https://support.apple.com/en-us/102624) avant que vous la vidiez. C'est agaçant, si vous vouliez les gigaoctets tout de suite. C'est aussi pourquoi vous pouvez remettre le fichier en place. Un outil qui supprime directement peut annoncer l'espace immédiatement, et alors il n'y a plus rien à restaurer.

Ceux-ci restent, même si une analyse les a trouvés. La liste est celle qu'utilise la garde de suppression de LightMac. Elle est vérifiée quand le plan est établi, et de nouveau juste avant tout déplacement. Si le fichier a changé entre-temps, il reste. Si la liste des fichiers ouverts ne peut pas être lue, rien ne bouge.

| Laissez ceci de côté | Pourquoi |
| --- | --- |
| Documents, Bureau, Images, Musique, Films, Public | Ce sont vos fichiers. Un nettoyeur qui les propose vise la mauvaise chose. |
| Les bibliothèques Photos, Musique, TV et iMovie, où qu'elles se trouvent | Une bibliothèque `.photoslibrary` est la bibliothèque, même si elle n'est pas dans Images. |
| Mail, Messages, calendriers, contacts et données de compte | Ils vivent sous `~/Library` et ont l'air techniques. Ce sont les courriels et les messages. |
| Trousseaux, `~/.ssh`, `~/.gnupg`, coffres de mots de passe, `~/.aws`, `~/.kube` | C'est ainsi que vous vous connectez. Le perdre n'est pas une reconstruction de cache. |
| Sauvegardes iPhone et iPad | `~/Library/Application Support/MobileSync` est une copie du téléphone. |
| iCloud Drive et stockage cloud | Ces dossiers sont ce que macOS synchronise. |
| Profils de navigateur | Historique, identifiants enregistrés, signets. À l'intérieur, seuls les dossiers qui sont réellement des caches (Cache, Code Cache, GPUCache et le cache des service workers) sont permis. |
| La Corbeille | La vider est une décision séparée. Un nettoyage n'a pas à la prendre. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | C'est macOS. |

Tout ce qui est hors de votre dossier personnel, y compris `/Library` et `/Applications`, est aussi exclu d'un nettoyage en un clic. Seule exception : vos propres fichiers temporaires, que macOS garde dans `/var/folders`. Désinstaller une application est un autre travail, et il doit toujours nommer chaque reste.

## Est-il sûr de supprimer ~/Library/Caches ?

Oui, pour une application qui ne tourne pas. `~/Library/Caches` est bien un cache. Apple le traite comme tel, et une application est censée survivre à sa perte. Le premier lancement ensuite est plus lent. C'est tout le coût. Vous avez échangé de l'espace disque contre une attente. La page d'Apple sur un Mac lent énumère un disque plein, la mémoire, une application qui ne convient pas à la machine, des applications laissées en cours d'exécution, et Utilitaire de disque. [Un nettoyeur n'y figure pas.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` est différent. Les applications y conservent des bases de données. Un dossier avec « Cache » dans le nom, à côté d'un fichier SQLite, d'un fichier Realm, d'une base de données KeePass (`.kdbx`) ou d'une table LevelDB (`.ldb`, qui est la façon dont beaucoup d'applications Electron stockent leurs propres données), n'est pas sûr à balayer à cause du nom.

LightMac laisse ce dossier à votre décision. Il est affiché. Il n'est pas coché. Si l'analyse ne peut pas lire tout le dossier, ou si le dossier est trop volumineux pour terminer la vérification, la même chose se produit : il reste décoché. Deviner « probablement sans risque » est la façon dont un magasin de courriels ou un historique de discussion se fait appeler fichier indésirable.

Les images disque et les paquets d'installation reçoivent le même traitement lorsqu'ils se trouvent hors de `~/Library` : `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw`, et le reste. Un paquet peut être un téléchargement que vous pouvez récupérer à nouveau. Il peut aussi être la seule copie de quelque chose que vous avez construit. Le nettoyage en un clic n'a pas à choisir.

Deux autres cas que l'on rencontre sur un Mac de développeur, et qui n'appartiennent pas à ce même clic. Un dossier de projet avec des changements git non validés reste à votre choix. Il en va de même pour les modèles d'IA locaux (Ollama, LM Studio, un cache Hugging Face). Ils sont volumineux, ils peuvent être retéléchargés, et ce ne sont toujours pas des journaux. Les anciens arbres `node_modules` forment une liste séparée, avec leur propre bouton, parce qu'un fichier de verrouillage manquant signifie qu'ils pourraient ne pas revenir.

## Comment savoir si un nettoyeur Mac est sûr ?

Regardez une ligne.

Un chemin que vous reconnaissez est un début. Une raison est la ligne suivante : un cache qui repoussera, un installateur pour une application que vous avez déjà, le reste d'une application disparue. « Fichiers indésirables système » et « 200 Go d'encombrants » ne sont pas des raisons. Ce sont la catégorie qu'Apple vous a déjà dit de ne pas gérer comme une catégorie.

Rien dans cette liste ne devrait être coché pour vous si sa perte coûterait de vraies données. Les journaux, les fichiers temporaires et les caches sans rien à reconstruire le peuvent. Les fichiers que vous pourriez encore vouloir ne le peuvent pas. Le nettoyage en un clic de LightMac prend les éléments inutilisés, et l'app coche aussi les caches utilisés récemment qui reviennent tout seuls. Les éléments à réviser sont sur une deuxième liste. Vous l'ouvrez. Vous les cochez. Le bouton déjà pressé ne les inclut pas.

Regardez ensuite où va le fichier. La Corbeille, avec un moyen de le remettre en place, est le minimum.

Vider un vrai cache vous rend de l'espace disque. L'application passe ensuite du temps à reconstruire ce cache. Cela ne rend pas le Mac plus rapide. Si la machine est lente et que le disque est à moitié vide, la cause est l'une des vérifications dans [Pourquoi mon Mac est-il lent ?](/fr/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Sources

- Apple, [Modifier les réglages de stockage sur Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Les Données système « ne peuvent pas être gérées » comme catégorie.
- Apple, [Libérer de l'espace de stockage sur Mac](https://support.apple.com/en-us/102624). Mis à jour le 16 octobre 2026. La Corbeille conserve les octets jusqu'à ce que vous la vidiez.
- Apple, [Si votre Mac fonctionne lentement](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
