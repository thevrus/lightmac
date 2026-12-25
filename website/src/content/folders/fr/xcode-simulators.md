---
title: "Puis-je supprimer les simulateurs Xcode ? Appareils contre runtimes, en sécurité"
description: Oui, mais deux choses différentes se cachent sous un même nom. Les appareils contiennent vos applications de test et vos données. Les runtimes sont les grosses images du système, et Xcode peut les retélécharger.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: Surtout. Un runtime est un téléchargement que vous pouvez récupérer à nouveau. Un appareil contient les applications et données que vous y avez mises, et celles-ci ne reviennent pas.
comesBack: Un runtime se retélécharge depuis Xcode. Un appareil supprimé peut être refabriqué, vide. Ses applications et données ont disparu.
lightmac: Le nettoyage en un clic ne prend qu'un simulateur dont le runtime a été supprimé, puisqu'il ne peut plus démarrer. Tout autre simulateur attend votre choix.
measured: 23 GB dans CoreSimulator/Devices sur 6 simulateurs répartis sur 2 runtimes (iOS 26.5 et iOS 27.0) ; le plus gros simulateur fait 6.07 GB et le plus petit 2.35 GB, sur Xcode 27.3 (décembre 2026)
---

Oui, vous pouvez supprimer des simulateurs, mais « simulateur » signifie deux choses, et elles se comportent différemment. Un runtime est l'image du système d'exploitation, et Xcode la retélécharge chaque fois que vous le demandez. Un appareil est un téléphone simulé avec ses propres applications et données. Supprimer un appareil est plus proche d'effacer un téléphone que de vider un cache.

## Quelle est la différence entre un appareil simulateur et un runtime ?

Un runtime est le système iOS (ou watchOS, tvOS, visionOS) lui-même. Un appareil est un modèle, comme un iPhone, configuré pour fonctionner sur un runtime.

| | Appareil | Runtime |
| --- | --- | --- |
| Ce que c'est | Un téléphone simulé, avec ses applications, réglages et fichiers | L'image du système que l'appareil démarre |
| Où | `~/Library/Developer/CoreSimulator/Devices`, un dossier par appareil | Géré par Xcode, pas à l'intérieur de ce dossier |
| Perdu si supprimé | Vos applications de test et leurs données | Rien dans le runtime. Les appareils construits dessus cessent de démarrer jusqu'à sa réinstallation, et le nettoyage de LightMac les prend alors |
| Supprimer avec | Device Hub, ou `simctl delete` | Xcode > Réglages > Composants, ou `simctl runtime delete` |

Sur l'un de nos Mac, le dossier Devices faisait 23 Go sur 6 simulateurs répartis sur 2 runtimes. Le plus gros simulateur faisait 6,07 Go et le plus petit 2,35 Go. `xcrun simctl runtime list` montrait les deux runtimes comme des images disque séparées, de sorte que ces 23 Go ne les incluaient pas.

## Comment supprimer des runtimes inutilisés ?

Dans Xcode, choisissez Xcode > Réglages et cliquez sur Composants. [La documentation d'Apple](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) indique qu'Xcode affiche chaque composant installé avec le stockage que vous pouvez récupérer. Sous Autres plateformes installées, cliquez sur le bouton d'information à côté d'un runtime et cliquez sur Supprimer. Pour en récupérer un, utilisez le bouton Obtenir, ou Ajouter des plateformes pour une version plus ancienne.

Depuis le Terminal, répertoriez d'abord. Répertorier ne fait que lire :

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` montre les options de suppression : un runtime précis, `--notUsedSinceDays <days>`, `--unusable` ou `--outdated`. Il a aussi `--dry-run`, qui affiche ce qui serait supprimé et ne supprime rien. Exécutez-le d'abord.

## Que fait simctl delete unavailable ?

Il supprime les appareils simulateurs que l'Xcode actuel ne peut pas exécuter. `xcrun simctl help delete` le décrit comme supprimant les « appareils non pris en charge par le SDK Xcode actuel ». Après la suppression d'un runtime, les appareils construits dessus restent sans moyen de démarrer, et cette commande les vide.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

La première commande montre quels appareils sont marqués indisponibles. Le même texte d'aide répertorie deux autres formes. `unused-default` supprime les appareils par défaut jamais utilisés, et `all` supprime chaque appareil. Un appareil supprimé ainsi a disparu. Ses applications et ses données ne reviennent pas.

## Est-il sûr de supprimer un appareil simulateur ?

C'est sûr pour votre Mac et pour votre code source. Rien dans un appareil n'est une source. Ce que vous perdez est tout ce que vous y avez configuré : un compte de test connecté, une base de données remplie à la main, un état d'application amorcé. Si vous reconstruisez cela depuis un script, la suppression ne coûte rien. Sinon, gardez l'appareil.

Vous pouvez toujours en fabriquer un nouveau. Device Hub, qu'Apple documente sous [Gérer vos appareils simulés et physiques](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub), crée un simulateur pour tout runtime installé, ou `xcrun simctl create <name> <device type> [<runtime>]` fait la même chose. Le nouvel appareil démarre vide.

Ne faites pas glisser le dossier CoreSimulator dans la Corbeille à la main. Xcode et `simctl` conservent une liste d'appareils, et un dossier retiré dans leur dos laisse des entrées qui pointent vers rien.

## Ce que LightMac fait avec les simulateurs

LightMac traite un appareil simulateur comme froid, et son nettoyage en un clic n'en prend un que lorsque son runtime a été supprimé, puisqu'il ne peut plus démarrer. Tout autre appareil attend votre choix, parce qu'il peut contenir des applications et des données que vous voulez. Un appareil que LightMac supprime va dans la Corbeille, et Annuler le remet en place.

Les plus petits fichiers de simulateur sont de simples caches. Le dossier `data/tmp` de chaque appareil et `~/Library/Logs/CoreSimulator` sont des fichiers indésirables. `CoreSimulator/Caches`, les simulateurs de playground dans `~/Library/Developer/XCPGDevices` et les simulateurs d'aperçu SwiftUI dans `~/Library/Developer/Xcode/UserData/Previews` sont des caches que Nettoyer dans l'app prend, même utilisés récemment. La commande `clm` attend qu'ils soient inutilisés depuis 3 jours. Un simulateur de ce runtime reconstruit son cache à son prochain démarrage. La liste complète se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Les dossiers Xcode voisins suivent des règles différentes. [DerivedData](/fr/folders/xcode-deriveddata/) est une sortie de build qui revient au prochain build, et le [support d'appareils](/fr/folders/xcode-device-support/) revient quand un appareil avec cette version du système se connecte. Pour savoir combien de temps dure chaque attente, voir [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Télécharger et installer des composants Xcode supplémentaires](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Réglages des composants, le chiffre de stockage récupérable, et la suppression d'un runtime.
- Apple, [Gérer vos appareils simulés et physiques dans Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Ajouter et supprimer des simulateurs.
- `xcrun simctl help delete`, `xcrun simctl runtime help` et `xcrun simctl help create`, exécutés avec Xcode 27.3 sous macOS. Les options de suppression et de runtime citées ci-dessus.
