---
title: "Puis-je supprimer Docker.raw ? Pourquoi il semble énorme et ne rétrécit pas"
description: Non. Docker.raw est l'image disque entière de Docker Desktop, de sorte que le supprimer perd chaque image, conteneur et volume. Le Finder affiche sa taille maximale, pas ce qu'il utilise.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: Non. Il contient chaque image, conteneur et volume de Docker Desktop. Élaguez depuis l'intérieur de Docker à la place.
comesBack: Les images et le cache de build reviennent avec un pull ou un build. Les volumes et tout ce que vous avez créé dans des conteneurs ne reviennent pas.
lightmac: Révision uniquement, et ne fait pas partie de Nettoyer. LightMac ne supprime jamais Docker.raw ni les volumes. Il peut exécuter deux commandes d'élagage étroites pour vous.
---

Non, ne supprimez pas Docker.raw. Sur un Mac, Docker Desktop conserve ses conteneurs et images Linux dans un gros fichier d'image disque, et ce fichier est tout le stockage de Docker. Supprimez-le et chaque image, conteneur et volume part avec lui. Si vous voulez l'espace, élaguez depuis l'intérieur de Docker et lisez d'abord la taille réelle du fichier.

## Où se trouve Docker.raw sur un Mac ?

La FAQ Mac de Docker donne `~/Library/Containers/com.docker.docker/Data/vms/0/data` comme dossier, avec `Docker.raw` dedans. L'emplacement actuel est affiché dans les Réglages sous Ressources VM, et vous pouvez le changer là avec Emplacement de l'image disque et Appliquer. Docker déconseille de déplacer le fichier dans le Finder, parce que Docker Desktop peut perdre sa trace.

Le chemin peut différer sur votre Mac si l'emplacement de l'image disque a été changé, alors vérifiez les Réglages avant de chercher dans le Finder. Le Mac que nous avons mesuré n'a pas Docker installé, de sorte que cette page n'a pas de mesure de taille qui lui soit propre.

## Pourquoi le Finder affiche-t-il un énorme Docker.raw ?

Le Finder, et beaucoup d'autres outils, signalent la taille maximale du fichier, pas l'espace qu'il utilise. L'image disque grandit à mesure que vous l'utilisez. L'exemple propre de Docker est un fichier qui utilise environ 2,3 Go sur le disque contre un maximum de 64 Go. Un Docker.raw que le Finder appelle 64 Go peut n'occuper qu'une petite fraction de cela.

Pour voir le chiffre réel, exécutez ceci dans le dossier de données :

```
ls -klsh Docker.raw
```

Le premier nombre est les blocs réellement utilisés. Pour ce qui se trouve dans l'image, utilisez `docker system df -v`.

## Pourquoi le fichier ne rétrécit-il pas après un élagage ?

L'élagage libère de l'espace dans le disque Linux, et Docker doit ensuite rendre cet espace au Mac. La FAQ de Docker indique que supprimer des images libère de l'espace, mais que l'espace n'est pas libéré automatiquement quand des fichiers sont supprimés dans des conteneurs en cours d'exécution, et que l'hôte peut prendre quelques minutes à afficher le changement.

Pour demander à Docker de rendre l'espace, la FAQ donne cette commande :

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Vérifiez le résultat avec `ls -klsh Docker.raw` et non avec le chiffre de taille maximale du Finder.

## Que supprime docker system prune ?

Par défaut, il supprime les conteneurs arrêtés, les réseaux non utilisés par un conteneur, les images pendantes et le cache de build inutilisé. Il demande d'abord une confirmation. Les volumes sont conservés sauf si vous ajoutez un indicateur.

| Commande | Ce qu'elle supprime |
| --- | --- |
| `docker system df` | Rien. Elle montre l'espace utilisé par les images, conteneurs, volumes et cache de build |
| `docker image prune` | Les images pendantes uniquement. `-a` ajoute chaque image qu'aucun conteneur n'utilise |
| `docker builder prune` | Le cache de build. `--filter until=168h` le limite au cache plus vieux qu'une semaine |
| `docker system prune` | Conteneurs arrêtés, réseaux inutilisés, images pendantes, cache de build |
| `docker system prune --volumes` | Ce qui précède, plus les volumes anonymes qu'aucun conteneur n'utilise |

Les volumes sont l'endroit où vivent les bases de données et d'autres données, alors laissez-les de côté sauf si vous savez ce que contient chacun. Répertoriez-les d'abord avec `docker volume ls`. Docker les tient hors de l'élagage par défaut pour que des données importantes ne soient pas supprimées par accident.

## Comment rendre Docker.raw plus petit définitivement ?

Réduire la taille de l'image disque dans les Réglages sous Ressources VM définit un nouveau maximum. La FAQ de Docker est claire sur le coût : réduire le maximum supprime l'image disque actuelle, et tous les conteneurs et images sont perdus. Sauvegardez d'abord tout ce dont vous avez besoin, et exportez toutes les données de volume qui vous importent.

L'ordre est donc : exécutez `docker system df`, élaguez ce qui est récupérable, exécutez la commande de récupération, puis vérifiez la taille réelle. Redimensionnez seulement si vous acceptez de repartir de zéro avec Docker.

## Ce que LightMac fait avec Docker

Docker est en révision, et rien de tout cela ne fait partie du nettoyage en un clic. L'écran Développeur > Docker de LightMac montre ce que l'élagage propre de Docker libérerait, lu depuis `docker system df`. Un bouton exécute exactement `docker builder prune -f --filter until=168h` et `docker image prune -f`, et rien d'autre. Il demande d'abord, parce que cet élagage est celui de Docker et est définitif : pas de Corbeille, pas d'Annulation. Il ne supprime jamais Docker.raw ni les volumes.

Les images disque d'OrbStack, Colima, Lima, Tart, minikube et Podman sont protégées et jamais supprimées. Nettoyer dans l'app prend le cache local Buildx à `~/.docker/buildx/cache`, même utilisé récemment. La commande `clm` attend qu'il soit inutilisé depuis 3 jours. Les modèles Docker Model Runner dans `~/.docker/models` attendent en révision, puisque `docker model pull` les récupère à nouveau. Les fichiers que LightMac supprime lui-même vont dans la Corbeille, et Annuler les remet en place. La liste complète se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Les données de Docker ne sont qu'un des gros stockages. Les [modèles Ollama](/fr/folders/ollama-models/) et les [téléchargements Hugging Face](/fr/folders/huggingface-cache/) ne reviennent aussi qu'en retéléchargeant, et le [cache Homebrew](/fr/folders/homebrew-cache/) est le moins coûteux. L'attente pour chacun se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Docker, [FAQ pour Docker Desktop pour Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Chemin de l'image disque, taille maximale contre taille réelle, commande de récupération, redimensionnement.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). Ce qu'il supprime, et `--volumes`.
- Docker, [Élaguer les objets Docker inutilisés](https://docs.docker.com/engine/manage-resources/pruning/). Élagage des images, conteneurs, volumes et cache de build, et filtres `until`.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` pour le détail.
- Docker, [Réglages Docker Desktop](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Emplacement de l'image disque et limite d'utilisation du disque.
