---
title: "Où Ollama stocke-t-il les modèles sur un Mac, et puis-je les supprimer ?"
description: Ollama conserve les modèles dans ~/.ollama/models. Retirez-en un avec ollama rm et retirez-le plus tard. Ne supprimez pas de fichiers à la main, et OLLAMA_MODELS déplace le dossier.
date: 2026-12-18
path: ~/.ollama/models
safe: Oui, une fois que vous acceptez le retéléchargement. Utilisez ollama rm, pas le Finder, pour que les enregistrements propres d'Ollama restent corrects.
comesBack: Oui, avec ollama pull. L'attente est le téléchargement, et les modèles sont volumineux.
lightmac: Révision uniquement. Les modèles ne font jamais partie du nettoyage en un clic. Nettoyer dans l'app prend les journaux Ollama et ses caches d'application.
measured: 46 GB dans ~/.ollama/models sur l'un de nos Mac, trois modèles de 7.7 GB, 18 GB et 23 GB (décembre 2026)
---

Ollama stocke les modèles dans `~/.ollama/models` sur un Mac. Vous pouvez en supprimer n'importe lequel, parce que `ollama pull` en retélécharge un. Utilisez `ollama rm` pour cela, pour que la liste propre d'Ollama reste en phase avec le disque.

## Où Ollama conserve-t-il ses modèles ?

La FAQ d'Ollama donne `~/.ollama/models` sous macOS. Sur l'un de nos Mac, ce dossier contenait 46 Go pour trois modèles, de 7,7 Go, 18 Go et 23 Go, et `ollama list` les montrait tous modifiés pour la dernière fois deux mois plus tôt. À l'intérieur, nous avons vu des dossiers `blobs` et `manifests`. Les blobs sont des fichiers nommés par hachage, de sorte que vous ne pouvez pas dire depuis le Finder quel modèle possède quel fichier.

## Comment voir et supprimer des modèles ?

```
ollama list
ollama rm MODEL
```

`ollama list` affiche chaque modèle avec sa taille et quand il a été modifié. Le texte d'aide de `ollama rm` se lit « Remove a model » et prend un ou plusieurs noms de modèles, de sorte que `ollama rm gemma4` est la forme qu'utilise la documentation CLI d'Ollama.

Pour en récupérer un :

```
ollama pull MODEL
```

## Puis-je supprimer des fichiers dans le dossier blobs à la main ?

Ne le faites pas. Les noms de blobs sont des hachages, et vos manifestes pointent vers eux. Un fichier que vous retirez à la main peut laisser un modèle qui figure toujours dans `ollama list` et échoue à s'exécuter. `ollama rm` supprime un modèle via Ollama, qui sait ce qu'il possède. Nous n'avons pas pu trouver la documentation d'Ollama sur le partage des blobs entre modèles, alors nous laissons ce détail de côté et disons seulement ceci : utilisez la commande.

## Comment déplacer les modèles vers un autre disque ?

Définissez `OLLAMA_MODELS` au dossier que vous voulez. La FAQ d'Ollama indique que si vous exécutez Ollama comme une application macOS, définissez les variables d'environnement avec `launchctl`, puis redémarrez l'application :

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Copiez ou retirez les modèles vers le nouveau dossier, parce que le nouvel emplacement commence vide. Après un déplacement, l'ancien `~/.ollama/models` est le dossier à vider.

## Vaut-il la peine de supprimer des modèles que j'utilise rarement ?

Habituellement, oui, si vous manquez d'espace. Trois modèles prenaient 46 Go sur ce Mac, et chacun est à un téléchargement de taille connue. Un modèle que vous avez ouvert la semaine dernière n'est pas celui à supprimer. Un modèle d'il y a deux mois que vous n'avez pas exécuté depuis l'est.

| Quoi | Où | Revient |
| --- | --- | --- |
| Modèles | `~/.ollama/models` | `ollama pull MODEL`, un téléchargement complet |
| Journaux | `~/.ollama/logs` | Réécrits pendant qu'Ollama tourne |
| Caches d'application | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | Reconstruits par l'application |

## Ce que LightMac fait avec Ollama

Les modèles sont en révision. Ils sont volumineux et pas un cache, de sorte que LightMac les affiche et attend votre choix. Les journaux d'Ollama dans `~/.ollama/logs` sont des fichiers indésirables et vont dans le nettoyage en un clic. Nettoyer dans l'app prend les caches d'application dans `~/Library/Caches/com.electron.ollama` et `~/Library/Caches/ollama`, même utilisés récemment. La commande `clm` attend qu'ils soient inutilisés depuis 3 jours. Tout ce que LightMac supprime va dans la Corbeille, et Annuler le remet en place. La liste complète se trouve sur [Ce que LightMac nettoie](/fr/safety/).

D'autres dossiers de modèles locaux fonctionnent de la même façon : les [modèles LM Studio](/fr/folders/lm-studio-models/) et le [cache Hugging Face](/fr/folders/huggingface-cache/) attendent tous deux votre choix. Si vous exécutez aussi le lanceur de modèles de Docker, voir [Docker.raw](/fr/folders/docker-raw/). L'attente pour chaque dossier de développeur se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Ollama, [FAQ](https://docs.ollama.com/faq). Emplacement des modèles sous macOS, `OLLAMA_MODELS`, et définition de variables avec `launchctl` pour l'application Mac.
- Ollama, [Référence CLI](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` et `ollama rm --help`, exécutés localement. Liste des commandes et la ligne d'utilisation de `rm`.
