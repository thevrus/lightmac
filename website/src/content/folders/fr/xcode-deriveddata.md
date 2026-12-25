---
title: "Puis-je supprimer DerivedData d'Xcode ? Ce qu'il contient et ce qu'il coûte"
description: Oui. ~/Library/Developer/Xcode/DerivedData est une sortie de build. Le supprimer coûte un build complet et un nouvel index par projet, et rien de ce qui vous appartient ne s'y trouve.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Oui. Il contient des sorties de build, des index et des journaux. Vos sources, votre historique git et vos archives n'y figurent pas.
comesBack: Tout sauf les anciens journaux de build et de test. Le prochain build de chaque projet est un build complet, et l'indexation recommence.
lightmac: Nettoyer dans l'app prend DerivedData, même les dossiers récents quand Xcode est fermé. Le dossier d'un projet supprimé part tout de suite.
measured: 1.6 MB dans le dossier par défaut, et 1.4 GB du même type de sortie à l'intérieur d'un paquet Swift (décembre 2026)
---

Oui, vous pouvez supprimer DerivedData d'Xcode. `~/Library/Developer/Xcode/DerivedData` est l'endroit où Xcode met ce qu'il construit : produits compilés, index de code, journaux de build et copies de paquets Swift. Rien de tout cela n'est une source. Supprimez-le et le prochain build de chaque projet repart de zéro. C'est tout le coût.

## Qu'y a-t-il dans DerivedData ?

Un dossier par projet, nommé d'après le projet plus un hachage, comme `MyApp-abcdefghijklmnop`. À l'intérieur de chacun :

| Dossier | Ce qu'il contient |
| --- | --- |
| `Build` | Applications compilées, frameworks et fichiers d'objets intermédiaires |
| `Index.noindex` | L'index derrière la complétion de code, l'aller à la définition et la recherche |
| `Logs` | Journaux de build, de test et d'exécution, ceux du navigateur de rapports d'Xcode |
| `SourcePackages` | Paquets Swift extraits et artefacts binaires téléchargés |

À côté des dossiers de projets se trouvent des caches partagés, comme `ModuleCache.noindex` et `CompilationCache.noindex`. Tous les projets les utilisent, et le prochain build les remplit à nouveau.

## Est-il sûr de supprimer DerivedData ?

Oui. Hormis les anciens journaux de build et de test, rien là n'est perdu : un build réécrit tout. Quittez Xcode d'abord si vous le videz dans le Finder. Sinon Xcode peut écrire dans le dossier que vous venez de supprimer.

Xcode 27 a ajouté un élément de menu Supprimer les données dérivées, qui vide le dossier pour le projet que vous avez ouvert. Au [lab Xcode de la WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), l'équipe Xcode a donné deux bonnes raisons de l'utiliser : vous manquez d'espace disque, ou un build est bloqué. Ils ont aussi dit que le vider pour corriger un échec est habituellement contourner un bogue, et qu'un échec qui revient sans cesse mérite un rapport de bogue.

## Comment supprimer DerivedData ?

Trois façons, de la plus étroite à la plus large :

1. Dans Xcode 27, utilisez Supprimer les données dérivées pour le projet ouvert.
2. Pour voir le dossier, allez dans Xcode > Réglages > Emplacements et cliquez sur la flèche à côté du chemin Derived Data.
3. Pour tout vider, quittez Xcode et exécutez :

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

Cette commande saute la Corbeille. Faire glisser le dossier dans la Corbeille dans le Finder fait le même travail et peut être annulé.

## Pourquoi mon dossier DerivedData est-il presque vide ?

Sur l'un de nos Mac, le dossier par défaut contenait 1,6 Mo, qui n'étaient que deux caches partagés. La sortie de build se trouvait ailleurs. Un paquet Swift construit dans le Terminal a mis 1,4 Go dans son propre dossier `.build/out`, disposé comme DerivedData avec `Intermediates.noindex`, `Products` et `ModuleCache.noindex`. `swift build --help` nomme la raison : le moteur de build par défaut est maintenant Swift Build, le même moteur qu'utilise Xcode, et il écrit dans le dossier `.build` du paquet. Un script de build qui passe `xcodebuild -derivedDataPath <folder>` fait la même chose volontairement.

Vider `~/Library/Developer/Xcode/DerivedData` ne touche aucun de ces dossiers. Avant de décider que votre cache de build est petit, cherchez dans vos projets des dossiers `.build` et des dossiers nommés `DerivedData`.

## Supprimer DerivedData rend-il Xcode plus rapide ?

Pas à lui seul. Le premier build ensuite est plus lent, parce que rien n'est en cache. Les builds qui suivent tournent à la vitesse habituelle. Ce que le vider peut corriger est un état cassé : des résultats d'index périmés, un build qui échoue jusqu'à repartir à zéro, ou des aperçus qui refusent de se mettre à jour. Si ce n'est pas votre problème, le seul gain est l'espace disque.

## Ce que LightMac fait avec DerivedData

LightMac lit à quel projet appartient chaque dossier DerivedData. Quand le projet a disparu du disque, rien ne reconstruira jamais ce dossier, de sorte qu'il va dans le nettoyage en un clic tout de suite. Quand le projet existe encore, Nettoyer dans l'app laisse un dossier utilisé récemment tant que Xcode est ouvert. Quand Xcode est fermé, il peut prendre le dossier d'un projet récent, et le build suivant sera complet. La commande `clm` attend que le dossier soit inutilisé depuis 3 jours. Tout ce que LightMac supprime va dans la Corbeille, et Annuler le remet en place. La liste complète de ce qu'il peut nettoyer se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Les autres gros dossiers Xcode fonctionnent différemment. Les [simulateurs](/fr/folders/xcode-simulators/) contiennent les applications et données que vous y avez mises. Le [support d'appareils](/fr/folders/xcode-device-support/) ne revient que lorsque vous rebranchez cet appareil, et les [archives](/fr/folders/xcode-archives/) ne reviennent jamais. Combien de temps vous attendez après la suppression de chaque dossier de développeur se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Lab de groupe Xcode Tips and Tricks](https://developer.apple.com/videos/play/wwdc2026/8013/), session 8013 de la WWDC26. Le menu Supprimer les données dérivées, et quand l'équipe Xcode pense que vous devriez l'utiliser.
- Apple, page man `xcodebuild(1)` (`man xcodebuild` dans le Terminal). `-derivedDataPath` définit le dossier des données dérivées.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), le moteur de build derrière Xcode et, par défaut, `swift build`. Confirmé avec `swift build --help` sur Swift 6.4.
