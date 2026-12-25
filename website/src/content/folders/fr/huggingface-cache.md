---
title: "Puis-je supprimer le cache Hugging Face ? Où vivent les modèles et les jetons"
description: Oui. ~/.cache/huggingface/hub contient des modèles et jeux de données retéléchargeables. Utilisez hf cache rm pour les supprimer, et laissez le fichier de jeton dans le dossier au-dessus.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Oui pour hub, datasets et xet, qui se retéléchargent à la prochaine utilisation. Non pour le fichier de jeton à côté d'eux.
comesBack: Oui. La prochaine fois qu'une bibliothèque demande un modèle ou un jeu de données, elle le retélécharge.
lightmac: Révision uniquement. hub, datasets et xet sont répertoriés, jamais dans le nettoyage en un clic, et le fichier de jeton n'est jamais dans la liste.
measured: Vide sur l'un de nos Mac en décembre 2026 (0 octet)
---

Oui, vous pouvez supprimer le contenu du cache Hugging Face. `~/.cache/huggingface/hub` contient des modèles et jeux de données qui se retéléchargent la prochaine fois que quelque chose les demande. Le seul fichier à garder est le jeton, qui se trouve dans le dossier au-dessus.

## Où Hugging Face stocke-t-il les modèles sur un Mac ?

Par défaut dans `~/.cache/huggingface/hub`. La documentation Hugging Face appelle le dossier au-dessus `HF_HOME`, et dit qu'il contient votre jeton et le cache. Si `XDG_CACHE_HOME` est défini et que `HF_HOME` ne l'est pas, le dossier personnel devient `$XDG_CACHE_HOME/huggingface`.

| Dossier ou fichier | Variable | Ce qu'il contient |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | Le parent de tout ce qui suit |
| `hub` | `HF_HUB_CACHE` | Modèles, jeux de données et espaces du Hub |
| `datasets` | `HF_DATASETS_CACHE` | Jeux de données chargés par la bibliothèque `datasets` |
| `xet` | `HF_XET_CACHE` | Éclats de téléversement et données de préparation de la couche de stockage Xet |
| `assets` | `HF_ASSETS_CACHE` | Fichiers que d'autres bibliothèques mettent en cache, comme des données prétraitées |
| `token` | `HF_TOKEN_PATH` | Votre jeton d'accès |

Le cache sur le Mac que nous avons mesuré était vide, de sorte qu'il n'y a pas de chiffre de taille pour lui. Les modèles font couramment plusieurs Go chacun, ce qui explique pourquoi ce dossier vaut un coup d'œil sur un Mac qui a exécuté `transformers` ou `diffusers`.

## Comment voir ce qu'il y a dans le cache ?

```
hf cache ls
```

Par défaut, il regroupe par dépôt et affiche la taille, la date du dernier accès et la date de dernière modification. Ajoutez `--revisions` pour répertorier chaque instantané. Les filtres prennent des tailles et des âges, comme `--filter "size>1GB"` et `--filter "accessed>30d"`. `--sort size:desc` met le plus gros en premier.

## Comment supprimer une partie en toute sécurité ?

Utilisez `hf cache rm`. Il prend un dépôt comme `model/bert-base-cased` ou un hachage de révision, demande avant de supprimer, et a une prévisualisation :

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

Il supprime définitivement, de sorte qu'il n'y a pas d'étape Corbeille. Pour tout vider de ce qui n'a pas été utilisé depuis un an, la documentation le combine avec `ls` :

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

Pour supprimer un fichier, comme une seule quantification GGUF, passez un URI de fichier `hf://`. Hugging Face dit que le fichier est retéléchargé quand il sera à nouveau nécessaire.

`hf cache prune` supprime les révisions auxquelles aucune branche ni étiquette ne pointe, les fichiers `.incomplete` restants de téléchargements interrompus, et les blobs partagés qu'aucun dépôt en cache n'utilise. Il prend aussi `--dry-run`.

## Pourquoi le dossier de cache est-il plein de liens symboliques ?

À l'intérieur de chaque dossier de dépôt, `snapshots` contient des liens symboliques qui pointent vers des fichiers dans `blobs`. Un fichier identique dans deux révisions est stocké une fois. C'est pourquoi supprimer un dossier d'instantané à la main peut laisser les blobs derrière, et pourquoi `hf cache rm` est la meilleure voie. Il ne supprime les blobs que quand aucune autre révision en cache ne les utilise. Hugging Face écrit aussi un fichier `CACHEDIR.TAG` pour que les outils de sauvegarde sachent que le dossier est retéléchargeable.

## Puis-je supprimer le dossier xet ?

Oui. Le guide Hugging Face indique que pour récupérer l'espace utilisé par Xet, ou pour déboguer un problème de cache, vous pouvez supprimer le répertoire `xet` entièrement. Il contient des éclats et des données de préparation pour les téléversements, et les fichiers téléchargés restent dans `hub`. Si un téléversement a été interrompu, il devra peut-être recommencer.

## Puis-je supprimer le fichier de jeton ?

Vous le pouvez, mais alors vous êtes déconnecté et les modèles à accès limité ou privés ne se téléchargeront pas avant votre prochaine connexion. LightMac ne le répertorie jamais. Le fichier est `~/.cache/huggingface/token`, ou là où pointe `HF_TOKEN_PATH`. Si `HF_TOKEN` est défini dans votre environnement, cette valeur a priorité sur le fichier.

## Ce que LightMac fait avec le cache Hugging Face

`~/.cache/huggingface/hub`, `datasets` et `xet` sont en révision. Ils sont affichés avec leurs tailles et attendent votre choix, puisqu'un gros modèle est un téléchargement lent. Ils ne font pas partie du nettoyage en un clic. Le fichier de jeton n'est jamais dans la liste. Tout ce que LightMac supprime va dans la Corbeille, et Annuler le remet en place. La liste complète se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Si vous exécutez des modèles localement, vous avez probablement plus d'un stockage : [Ollama](/fr/folders/ollama-models/) et [LM Studio](/fr/folders/lm-studio-models/) conservent chacun leur propre copie d'un modèle que vous avez aussi tiré ici. L'attente pour chacun se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Hugging Face, [Comprendre la mise en cache](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Emplacement par défaut, disposition des dossiers, `hf cache ls`, `rm`, `prune`, le répertoire `xet`, `CACHEDIR.TAG`.
- Hugging Face, [Variables d'environnement](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
