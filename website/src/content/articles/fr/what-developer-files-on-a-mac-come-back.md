---
title: "Les fichiers de développeur sur un Mac : ce que vous pouvez supprimer, et ce qui revient"
description: DerivedData, les simulateurs, node_modules et les images Docker reviennent pour la plupart. Les archives, les volumes et un fichier de verrouillage manquant ne reviennent pas. Voici l'attente pour chacun.
date: 2026-12-10
updated: 2026-12-18
---

La plupart des gros dossiers de développeur sur un Mac reviennent. La question utile est combien de temps vous attendez, et quels dossiers ne sont pas un cache. DerivedData se reconstruit à la prochaine compilation. Un arbre `node_modules` revient à partir d'un fichier de verrouillage. Une archive Xcode ne revient pas. Ni un volume Docker, ni un projet sans fichier de verrouillage.

## Puis-je supprimer DerivedData d'Xcode ?

Oui. `~/Library/Developer/Xcode/DerivedData` est une sortie de build : produits compilés, index, journaux et copies de paquets. Vos sources, votre historique git et vos archives n'y figurent pas.

Xcode 27 a ajouté un élément de menu Supprimer les données dérivées. Dans le [lab Xcode de la WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), un spectateur a remercié l'équipe pour cela, après des années à supprimer le dossier à la main. La réponse de l'équipe Xcode vaut la peine d'être conservée : manquer d'espace disque est une vraie raison de le faire, tout comme un build bloqué. Ils ont aussi dit ne pas penser que vous devriez avoir à le faire. Le supprimer est souvent un contournement pour un bogue, le vôtre ou le leur, et si le même échec revient, vous devriez leur envoyer un rapport au lieu d'en faire une habitude.

Utilisez ce menu pour le projet que vous avez ouvert. Si vous videz le dossier dans le Finder à la place, quittez Xcode d'abord. Le prochain build de chaque projet est un build complet, et l'indexation recommence. C'est tout le coût.

Si le projet lui-même a disparu, il n'y a rien à reconstruire. LightMac traite ce dossier DerivedData comme un fichier indésirable pour cette raison. Un dossier dont le projet est encore sur le disque est le cas avec l'attente.

## Puis-je supprimer iOS DeviceSupport et les archives Xcode ?

DeviceSupport, oui. Les archives, non. `~/Library/Developer/Xcode/iOS DeviceSupport` (et le dossier watchOS à côté) contient les symboles de débogage des appareils que vous avez branchés. Rebranchez le même appareil et Xcode les recopie. C'est une attente, pas un fichier perdu.

Les archives sont l'autre dossier dans la même zone, et ce ne sont pas un cache. Une archive est un build que vous avez exporté ou téléversé. La note de LightMac sur cette ligne est « Builds que vous avez expédiés ; gardez ceux dont vous pouvez avoir besoin pour déboguer. » Jetez-en une seulement quand vous êtes sûr de ne plus jamais avoir besoin des symboles de ce build. Rien ne la recrée.

## Puis-je supprimer les simulateurs iOS ?

Uniquement ceux qui ne peuvent plus démarrer, sauf si vous savez ce que contiennent les autres. Un appareil simulateur, sous `~/Library/Developer/CoreSimulator/Devices`, contient les applications et les données que vous y avez mises. C'est plus proche d'un téléphone que d'un cache. LightMac laisse un simulateur qui peut encore démarrer à votre choix. Celui que simctl signale comme indisponible, dont le runtime n'est pas installé, ne pourra jamais démarrer. Celui-là peut être traité sans risque comme froid.

Les runtimes eux-mêmes sont volumineux. Retirez-en un dont vous ne démarrez plus depuis Xcode, ou avec `simctl`, un runtime à la fois. Ne faites pas glisser le dossier CoreSimulator dans la Corbeille. Répertorier ce qui est installé ne fait que lire :

```
xcrun simctl runtime list
```

## Puis-je supprimer node_modules ?

Oui, si le projet a un fichier de verrouillage. Un dossier `node_modules` est l'ensemble des dépendances installées d'un projet. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) exige un `package-lock.json` (ou `npm-shrinkwrap.json`), supprime le contenu existant de `node_modules`, et installe exactement ce que dit le fichier de verrouillage. Il n'écrira pas de nouveau fichier de verrouillage. Yarn, pnpm et Bun ont leurs propres fichiers de verrouillage et font le même travail. L'attente est l'installation, et elle a besoin du réseau la première fois que les paquets ne sont pas déjà en cache.

Aucun fichier de verrouillage à côté du projet signifie que rien ne peut remettre cet arbre comme il était. LightMac ne propose pas ce dossier. Un projet dont le fichier de verrouillage a des changements non validés est aussi laissé pour vous. La liste des dépendances est son propre écran, avec son propre bouton. Le nettoyage en un clic ne prend les dossiers d'un projet que lorsqu'aucun fichier du projet n'a changé depuis 90 jours et que rien ne l'a ouvert. Les détails se trouvent sur [Puis-je supprimer node_modules dans d'anciens projets ?](/fr/folders/node-modules/).

Le cache de téléchargement du gestionnaire de paquets est un dossier différent : le cache de npm, celui de Yarn, le store de pnpm. La prochaine installation le remplit à nouveau. Supprimer le cache ne supprime pas le `node_modules` du projet, et supprimer `node_modules` ne vide pas le cache. Dix copies d'un même arbre peuvent aussi partager des blocs disque, de sorte qu'un titre qui additionne leurs tailles n'est pas l'espace que vous récupérez.

## Comment libérer de l'espace Docker sans perdre de données ?

Les images et le cache de build reviennent au prochain pull ou build. Les volumes ne reviennent pas. Ils contiennent des bases de données et d'autres données que vous avez créées dans Docker. `docker system df` montre ce qui est récupérable. `docker system prune` supprime les conteneurs arrêtés, les réseaux inutilisés, les images pendantes et le cache de build, et il demande d'abord. Laissez les volumes hors de cette commande.

Le fichier d'image disque, `Docker.raw`, n'en fait pas partie. Le Finder peut afficher sa taille maximale plutôt que les octets qu'il utilise, et le supprimer jette chaque image et conteneur. Cette distinction se trouve dans [Pourquoi le stockage du Mac reste plein après la suppression de fichiers](/fr/articles/why-mac-storage-numbers-disagree/). Quitter Docker quand vous avez terminé est la question de vitesse, dans [Pourquoi mon Mac est-il lent ?](/fr/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Où Ollama stocke-t-il les modèles, et puis-je les supprimer ?

[Ollama stocke les modèles dans `~/.ollama/models`](https://docs.ollama.com/faq) sur un Mac, sauf si `OLLAMA_MODELS` pointe ailleurs. `ollama ls` les répertorie. `ollama rm` supprime un modèle. Utilisez-le au lieu de supprimer des fichiers dans le dossier à la main. Les modèles reviennent avec `ollama pull`. Ils sont volumineux, et ce ne sont pas des journaux. LightMac ne les met pas dans le nettoyage en un clic.

Hugging Face conserve le cache du hub dans `~/.cache/huggingface/hub` par défaut. Le dossier au-dessus, `~/.cache/huggingface`, est `HF_HOME`, et [Hugging Face dit que ce dossier contient votre jeton et le cache.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) Le fichier de jeton est `~/.cache/huggingface/token`. Supprimez un modèle du cache du hub, ou avec `hf cache rm`. Laissez le fichier de jeton à sa place.

## L'attente, en un tableau

| Quoi | Revient ? | L'attente |
| --- | --- | --- |
| DerivedData, projet encore sur le disque | Oui, au prochain build | Un build complet et un nouvel index |
| DerivedData, projet disparu | Rien à reconstruire | Aucune |
| Symboles de support d'appareils | Oui, la prochaine fois que vous branchez cet appareil | La copie que fait Xcode |
| Archives | Non | Gardez tout build que vous pourriez encore devoir déboguer |
| Simulateur qui peut encore démarrer | Les données qu'il contient sont les vôtres | Votre décision |
| Simulateur dont le runtime a disparu | Uniquement si vous réinstallez ce runtime | Un téléchargement de plusieurs gigaoctets |
| `node_modules` avec un fichier de verrouillage | Oui | `npm ci`, ou l'équivalent pour Yarn, pnpm ou Bun |
| `node_modules` sans fichier de verrouillage | Non | Laissez-le |
| Cache npm, Yarn ou pnpm | Oui, à la prochaine installation | Un téléchargement |
| Images Docker et cache de build | Oui, au prochain pull ou build | Le téléchargement ou le build |
| Volumes Docker | Non | Laissez-les |
| Modèles Ollama ou Hugging Face | Oui, un téléchargement | Souvent long. Le jeton Hugging Face reste |

Chaque dossier a sa propre page, avec le chemin exact, les commandes et ce que LightMac en fait, sous [Dossiers](/fr/folders/).

Si une ligne dit que le dossier ne revient pas, il n'appartient pas à un nettoyage en un clic. Les fichiers qu'un nettoyeur doit refuser même lorsqu'ils se trouvent à côté d'un cache se trouvent dans [Ce qu'un nettoyeur Mac ne doit jamais supprimer](/fr/articles/what-a-mac-cleaner-must-never-delete/).

## Sources

- Apple, [Lab de groupe Xcode Tips and Tricks](https://developer.apple.com/videos/play/wwdc2026/8013/), session 8013 de la WWDC26. Le menu Supprimer les données dérivées, et pourquoi l'équipe Xcode préférerait que vous n'ayez pas besoin de l'utiliser.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Exige un fichier de verrouillage, supprime le contenu existant de `node_modules`, ne réécrit pas le fichier de verrouillage.
- Ollama, [FAQ : où les modèles sont stockés](https://docs.ollama.com/faq). Sur macOS, `~/.ollama/models`.
- Hugging Face, [Variables d'environnement](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` contient le jeton et le cache. Par défaut `~/.cache/huggingface`.
- Documentation Docker, [FAQ pour Docker Desktop pour Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Ce que `docker system prune` supprime, et ce que supprimer l'image disque détruit.
