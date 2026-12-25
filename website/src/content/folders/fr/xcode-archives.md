---
title: "Puis-je supprimer les archives Xcode ? Pourquoi Apple dit de garder les builds expédiés"
description: Seulement si le build n'est pas sur l'App Store ou TestFlight. Apple dit de garder l'archive de chaque build que vous distribuez, parce que les rapports de plantage ont besoin de son dSYM.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Seulement pour les builds que vous n'avez jamais expédiés. Apple dit de conserver l'archive de chaque build que vous distribuez.
comesBack: Non. Une archive est un build que vous avez fait une fois. Reconstruire les mêmes sources plus tard ne donne pas le même dSYM.
lightmac: Révision uniquement, jamais en un clic. LightMac répertorie les archives, et aussi les fichiers .xcarchive à l'intérieur des projets, pour que vous décidiez.
---

Seulement si vous n'avez jamais expédié ce build. `~/Library/Developer/Xcode/Archives` contient les archives que vous avez faites avec Produit > Archiver, et l'instruction d'Apple dans la documentation Xcode est nette : « Vous devez conserver l'archive Xcode de chaque build de votre application que vous distribuez. » Contrairement à la plupart des dossiers de développeur, rien ne refabrique une archive.

## Qu'y a-t-il dans une archive Xcode ?

Une archive est un build de votre application avec ses informations de débogage, stocké comme un bundle `.xcarchive`. [Créer une archive de votre application](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app) d'Apple indique que lorsque vous distribuez, Xcode repackage le contenu de l'archive pour la méthode que vous choisissez. Quand vous archivez, [Xcode rassemble tous les binaires et fichiers `dSYM`](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) de votre application et les stocke à l'intérieur.

Vous les voyez dans l'organisateur Archives : Fenêtre > Organisateur, choisissez votre application, et cliquez sur Archives sous Produits. Les fichiers se trouvent sous le chemin ci-dessus, de sorte que le Finder les montre aussi.

## Pourquoi Apple dit-il de garder les archives ?

Pour les rapports de plantage. Un binaire et son fichier `dSYM` sont liés par un UUID de build, et les deux ne sont compatibles que lorsque les UUID sont identiques. Reconstruisez les mêmes sources avec une autre version d'Xcode ou d'autres réglages de build et les UUID ne correspondent pas. La page d'Apple indique de garder « les fichiers `dSYM` des builds précis que vous distribuez ».

Sans le dSYM correspondant, un rapport de plantage est une liste d'adresses hexadécimales. Xcode ajoute les noms de symboles aux rapports de plantage quand les bons fichiers dSYM se trouvent sur le Mac. Apple dit aussi que sans l'archive, « vous pourriez ne pas pouvoir diagnostiquer un problème à partir des rapports de plantage. »

## Quelles archives est-il sûr de supprimer ?

| Archive | Sûr à supprimer ? |
| --- | --- |
| Un build que vous n'avez jamais téléversé ni exporté | Habituellement oui |
| Un build sur TestFlight ou l'App Store | Gardez-le, sauf si vous avez enregistré ses dSYM ailleurs |
| Le dernier build de chaque version expédiée | Gardez-le |
| Un build d'une version que personne ne peut encore exécuter | À votre choix |

Si vous avez téléversé des symboles avec un build, App Store Connect peut ajouter les noms de symboles aux rapports de plantage qu'il livre à l'organisateur Crashes. Vous pouvez aussi sélectionner une archive dans l'organisateur Archives et y télécharger des symboles de débogage, selon [l'aide Xcode d'Apple](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), ce qui aide si l'archive que vous avez encore les manque.

Vérifiez un dSYM contre un binaire avant de jeter l'archive :

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

Des UUID correspondants signifient que la paire va ensemble.

## Supprimer une archive libère-t-il beaucoup d'espace ?

Cela dépend de l'application. Chaque archive porte un build complet et ses symboles, de sorte que le dossier grandit à chaque version que vous expédiez. Vérifiez-le avant de décider, puisque la commande ne fait que lire :

```
du -sh ~/Library/Developer/Xcode/Archives
```

Nous n'avions pas de dossier Archives sur le Mac que nous avons mesuré, de sorte que cette page ne donne aucune taille.

## Ce que LightMac fait avec les archives

LightMac ne prend jamais une archive en un clic. Les archives sont dans le niveau révision : répertoriées pour que vous puissiez les voir, et supprimées seulement quand vous choisissez. Cela couvre `~/Library/Developer/Xcode/Archives` et tout `.xcarchive` à l'intérieur d'un projet. Tout ce que vous supprimez va dans la Corbeille, et Annuler le remet en place, mais une archive vidée depuis la Corbeille ne reviendra pas. Ce que Nettoyer peut prendre est répertorié sur [Ce que LightMac nettoie](/fr/safety/).

D'autres dossiers Xcode sont plus sûrs à vider. [DerivedData](/fr/folders/xcode-deriveddata/) est reconstruit par la prochaine compilation, et le [support d'appareils](/fr/folders/xcode-device-support/) est recopié quand un appareil se connecte. Combien de temps dure chaque attente : [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Construire votre application pour inclure des informations de débogage](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). UUID de build, conservation des fichiers dSYM, et l'instruction de conserver chaque archive distribuée.
- Apple, [Créer une archive de votre application](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). Ce qu'est une archive et l'organisateur Archives.
- Apple, [Diagnostiquer des problèmes à l'aide de rapports de plantage et de journaux d'appareils](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Conservez l'archive avant de distribuer.
- Apple, [Télécharger des symboles de débogage](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode insère des fichiers dSYM dans l'archive sélectionnée.
