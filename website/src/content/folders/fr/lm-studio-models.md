---
title: "Où LM Studio stocke-t-il les modèles, et puis-je les supprimer ?"
description: Oui. LM Studio conserve les modèles dans ~/.lmstudio/models, un dossier par éditeur et modèle. Retéléchargez-les avec lms get, et changez le dossier dans My Models.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Oui, une fois que vous acceptez le retéléchargement. Supprimez un modèle depuis My Models, ou supprimez son dossier.
comesBack: Oui, avec lms get ou le téléchargeur intégré. L'attente est le téléchargement.
lightmac: Révision uniquement. Les modèles ne font jamais partie du nettoyage en un clic. Nettoyer dans l'app prend les journaux du serveur et les caches d'application.
measured: Vide sur l'un de nos Mac en décembre 2026 (8 KB)
---

LM Studio conserve les modèles téléchargés dans `~/.lmstudio/models`, et oui, vous pouvez les supprimer. Chacun se retélécharge depuis l'application ou avec `lms get`. Ils sont volumineux, de sorte que le vrai coût est l'attente, et le dossier vaut la peine d'être vérifié si vous manquez d'espace.

## Où se trouve le dossier des modèles LM Studio ?

Le guide d'import de LM Studio montre la disposition comme `~/.lmstudio/models/`, puis un dossier d'éditeur, un dossier de modèle, et le fichier du modèle à l'intérieur. Son exemple est `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. Cette disposition suit la façon dont les modèles de Hugging Face sont nommés.

La documentation de LM Studio n'indique pas le chemin par défaut comme une règle, alors vérifiez l'onglet My Models pour le dossier qu'utilise votre copie. L'onglet est aussi l'endroit où le dossier se change. Sur le Mac que nous avons mesuré, `~/.lmstudio/models` faisait 8 Ko et était vide, de sorte que nous n'avons aucun chiffre de taille.

LightMac cherche aussi dans un deuxième endroit, `~/.cache/lm-studio/models`. Ce chemin est un détail de LightMac et ne vient pas de la documentation de LM Studio.

## Comment répertorier les modèles sur le disque ?

```
lms ls
```

La documentation CLI de LM Studio le décrit comme répertoriant les modèles téléchargés sur votre machine, avec taille, architecture et paramètres. `lms ls --detailed` en montre davantage par modèle, `--llm` et `--embedding` filtrent par type, et `--json` est pour les scripts.

## Comment retélécharger un modèle ?

```
lms get <model>
```

La documentation décrit `lms get` comme recherche et téléchargement. Ajoutez `@` et une quantification pour en choisir une, par exemple `llama-3.1-8b@q4_k_m`. `--gguf` et `--mlx` limitent les choix à un format. Sans nom de modèle, il affiche des recommandations choisies par le personnel.

## Comment supprimer un modèle ?

Supprimez-le dans l'application, ou retirez son dossier sous le répertoire des modèles. Nous n'avons trouvé aucune commande `lms` pour supprimer un modèle dans la documentation CLI de LM Studio, dont la liste de modèles locaux couvre chat, get, import, load, ls et ps. Nous ne pouvons donc pointer vers aucune.

## Comment changer le répertoire des modèles ?

Le guide de téléchargement de LM Studio indique que vous changez le répertoire des modèles dans l'onglet My Models. Déplacez les dossiers d'éditeurs existants dans le nouveau répertoire avec la même disposition, ou retéléchargez. `lms ls` lit le dossier que vous y avez défini.

## Qu'écrit d'autre LM Studio ?

| Quoi | Où | Revient |
| --- | --- | --- |
| Modèles | `~/.lmstudio/models` | Retéléchargé |
| Journaux du serveur | `~/.lmstudio/server-logs` | Écrits pendant que le serveur tourne |
| Caches d'application | Dans `~/Library/Caches` | Reconstruits par l'application |

Les discussions sont un dossier différent, `~/.lmstudio/conversations`, selon la documentation de discussion de LM Studio. Ce sont vos propres données et pas un cache.

## Ce que LightMac fait avec LM Studio

Les modèles dans `~/.lmstudio/models` et `~/.cache/lm-studio/models` sont en révision. LightMac les affiche et attend votre choix, parce que chacun est un gros téléchargement. Les journaux du serveur dans `~/.lmstudio/server-logs` sont des fichiers indésirables et vont dans le nettoyage en un clic, et Nettoyer dans l'app prend les caches d'application, même utilisés récemment. La commande `clm` attend qu'ils soient inutilisés depuis 3 jours. Tout ce que LightMac supprime va dans la Corbeille, et Annuler le remet en place. La liste complète se trouve sur [Ce que LightMac nettoie](/fr/safety/).

Un modèle que vous avez aussi tiré ailleurs prend de la place deux fois : voir [les modèles Ollama](/fr/folders/ollama-models/) et le [cache Hugging Face](/fr/folders/huggingface-cache/). L'attente pour chaque dossier de développeur se trouve dans [Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient](/fr/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- LM Studio, [Importer des modèles](https://lmstudio.ai/docs/app/advanced/import-model). La disposition `~/.lmstudio/models/`.
- LM Studio, [Télécharger un LLM](https://lmstudio.ai/docs/app/basics/download-model). Changer le répertoire des modèles dans My Models.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) et [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Indicateurs et utilisation.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). La liste des commandes `lms`.
- LM Studio, [Discussion](https://lmstudio.ai/docs/app/basics/chat). Le dossier des conversations.
