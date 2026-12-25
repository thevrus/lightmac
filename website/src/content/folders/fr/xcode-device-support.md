---
title: "Puis-je supprimer iOS DeviceSupport d'Xcode ? Ce qu'il contient et ce qui revient"
description: Oui. Les dossiers DeviceSupport sont des copies de symboles provenant d'appareils que vous avez branchés. Xcode les recopie, lentement, la prochaine fois que cette version du système se connecte.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Oui. Il contient des fichiers de symboles pour les appareils que vous avez connectés, pas vos projets ni vos archives.
comesBack: Oui, recopiés depuis l'appareil la prochaine fois qu'un appareil avec cette version du système se connecte. La première connexion ensuite est plus lente.
lightmac: Le nettoyage en un clic conserve la version du système la plus récente par plateforme et prend les plus anciennes après 60 jours d'inutilisation.
---

Oui, vous pouvez supprimer `~/Library/Developer/Xcode/iOS DeviceSupport`. C'est un cache de symboles de débogage pour les systèmes d'exploitation des appareils que vous avez connectés à Xcode. Rien de ce qui vous appartient ne s'y trouve. Si vous connectez à nouveau un appareil avec cette version du système, les symboles sont recopiés, et cette première connexion est lente.

Apple ne documente pas ce dossier, de sorte que cette page dit seulement à quoi sert le dossier et ce que LightMac a observé. Elle ne promet pas d'internals.

## Qu'y a-t-il dans iOS DeviceSupport ?

Un dossier par version du système d'un appareil que vous avez connecté, plus des dossiers frères pour les autres plateformes. Chacun contient les symboles de ce système, qu'Xcode utilise quand vous déboguez une application sur l'appareil. Votre application appelle du code système qui n'est pas dans votre projet, et ces symboles le décrivent.

| Dossier | Plateforme |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone et iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | D'autres Mac sur lesquels vous déboguez |

Vous ne verrez pas les quatre sur chaque Mac. Un dossier n'existe que pour une plateforme à partir de laquelle vous avez connecté un appareil. Sur l'un de nos Mac, aucun n'existait, parce qu'aucun appareil physique n'avait été branché.

## Est-il sûr de supprimer DeviceSupport ?

Oui. Ces fichiers sont des copies, et l'appareil est l'original. Si une version du système est ancienne et que vous n'avez aucun appareil qui l'exécute, vous n'aurez peut-être plus jamais besoin du dossier. Si c'est le cas, Xcode le récupère à nouveau. Le coût habituel est une attente pendant qu'Xcode prépare l'appareil au débogage.

Quittez Xcode avant de vider le dossier à la main. Cela évite qu'Xcode écrive dans un dossier que vous supprimez.

## Combien d'espace puis-je récupérer ?

Il contient un dossier pour chaque version du système que vous avez connectée, de sorte qu'un téléphone mis à jour à travers plusieurs versions peut en laisser plusieurs. Vérifiez la taille du vôtre avant de décider :

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

Cette commande ne fait que lire. Les dossiers des versions pour lesquelles vous n'avez plus d'appareil sont ceux qui valent la peine d'être supprimés. La version la plus récente est celle dont vous aurez le plus probablement besoin à votre prochaine connexion.

## Ce que LightMac fait avec DeviceSupport

LightMac conserve la version du système la plus récente dans chaque dossier de plateforme et la laisse de côté. Les versions plus anciennes vont dans le nettoyage en un clic une fois restées inutilisées 60 jours. Leurs caches de symboles partent après 3 jours. Tout ce qui est supprimé va dans la Corbeille, et Annuler le remet en place.

Cette règle conserve le dossier que vous utiliserez probablement et vide ceux que vous avez dépassés. La liste de ce que Nettoyer peut prendre se trouve sur [Ce que LightMac nettoie](/fr/safety/).

## DeviceSupport est-il la même chose que les simulateurs ou les archives ?

Non. DeviceSupport est pour les appareils physiques. Les [simulateurs](/fr/folders/xcode-simulators/) sont un dossier séparé, et un appareil simulateur contient des applications et des données qui ne reviennent pas. Les [archives](/fr/folders/xcode-archives/) sont des builds que vous avez expédiés, et Apple vous dit de les garder. Des trois, DeviceSupport est celui qui revient tout seul.

Combien de temps met chaque dossier de développeur à revenir se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Apple, [Construire votre application pour inclure des informations de débogage](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Ce que sont les symboles de débogage et pourquoi le débogage en a besoin.
- Apple, [Gérer vos appareils simulés et physiques dans Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Associer des appareils physiques à Xcode.
- Apple ne publie aucune page pour les dossiers DeviceSupport eux-mêmes. Les noms de dossiers et les dossiers frères par plateforme viennent de la vérification de nos propres Mac et des règles de LightMac.
