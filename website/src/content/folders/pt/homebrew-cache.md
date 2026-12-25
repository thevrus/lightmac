---
title: "Posso apagar a cache do Homebrew? brew cleanup e onde vive"
description: Sim. ~/Library/Caches/Homebrew contém só descargas. Execute brew cleanup, acrescente --prune=all para a esvaziar, e use -n primeiro para ver o que sairia.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Sim. Contém garrafas, casks e metadados transferidos. O software instalado vive noutro local.
comesBack: Uma descarga, da próxima vez que reinstalar ou atualizar um pacote cujo ficheiro foi removido.
lightmac: A limpeza da app leva as descargas Homebrew (downloads e Cask), mesmo recentes.
measured: 2.7 GB em ~/Library/Caches/Homebrew, dos quais downloads eram 2.3 GB, num dos nossos Macs em dezembro de 2026
---

Sim, pode apagar a cache do Homebrew. `~/Library/Caches/Homebrew` contém os ficheiros que o Homebrew transferiu, por isso removê-los custa uma descarga se reinstalar esse pacote mais tarde. Os seus formulae e casks instalados estão no prefixo do Homebrew, não nesta pasta. A forma mais segura de a limpar é o próprio `brew cleanup` do Homebrew.

## Onde está a cache do Homebrew?

Pergunte ao Homebrew:

```
brew --cache
```

No macOS, o valor por predefinição é `~/Library/Caches/Homebrew`. [A página de manual do Homebrew](https://docs.brew.sh/Manpage) diz que `$HOMEBREW_CACHE` a define («Use este diretório como cache de descargas»), por isso uma resposta diferente significa que essa variável está definida. Num dos nossos Macs, a pasta tinha 2.7 GB, e 2.3 GB disso estavam em `downloads`.

## O que remove o brew cleanup?

Segundo `brew help cleanup`, remove ficheiros de bloqueio obsoletos e descargas desatualizadas de todos os formulae e casks, e versões antigas de formulae instalados. Com nomes a seguir, faz isto só para esses pacotes. Também remove descargas com mais de 120 dias. Pode alterar esse limite com `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`.

O `brew cleanup` simples é conservador de propósito. Uma descarga recente, ou da versão que tem instalada, pode ficar.

## Como libero mais espaço?

Use as opções, por esta ordem:

| Comando | O que faz |
| --- | --- |
| `brew cleanup -n` | Execução a seco. Mostra o que seria removido, não remove nada. |
| `brew cleanup` | A limpeza padrão descrita acima. |
| `brew cleanup --prune=all` | Remove todos os ficheiros de cache. `--prune=<days>` remove os mais antigos do que esse número de dias. |
| `brew cleanup -s` | Esfrega a cache, incluindo descargas das versões mais recentes. As descargas de formulae e casks instalados continuam mantidas. |
| `brew cleanup --prune-prefix` | Só faz prune de ligações simbólicas e diretórios do prefixo e não remove mais ficheiros. |

Execute `brew cleanup -n` primeiro. O `-n` é a abreviatura de `--dry-run`, e é o único comando aqui que não lhe pode custar nada.

Se quer a pasta totalmente eliminada, o mesmo texto de ajuda dá `rm -rf "$(brew --cache)"`. Isso salta o Lixo, e os comandos simples acima fazem o trabalho com menos risco.

## O Homebrew limpa-se sozinho?

Parcialmente. Após `brew install`, `brew upgrade` e `brew reinstall`, o Homebrew executa limpeza para os pacotes que tocou, salvo se `$HOMEBREW_NO_INSTALL_CLEANUP` estiver definido. Uma limpeza completa também corre após o número de dias em `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, que por predefinição é 30. Como essas execuções estão ligadas a instalações e atualizações, um Mac onde raramente usa `brew` mantém descargas antigas durante muito tempo. É assim que uma cache chega a alguns gigabytes.

## O que acontece se a apagar e reinstalar?

Nada avaria. O Homebrew transfere outra vez o ficheiro bottle ou cask. Paga o tempo de descarga.

## O que o LightMac faz com a cache do Homebrew

O LightMac trata `~/Library/Caches/Homebrew/downloads` e a pasta `Cask` como descargas que podem ser obtidas outra vez, e a limpeza da app leva-as, mesmo usadas recentemente. O comando `clm` espera até estarem sem uso há 3 dias. Tudo o que remove vai para o Lixo, e Anular repõe-o. Limpar nunca executa `brew install`, `uninstall` ou `upgrade`. O que pode limpar está em [O que o LightMac limpa](/pt/safety/).

As outras caches de pacotes estão nas suas próprias páginas: [npm, pnpm e Yarn](/pt/folders/npm-pnpm-yarn-caches/) e [Gradle, Cargo e Maven](/pt/folders/gradle-cargo-maven-caches/). A espera de cada uma está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Homebrew, [Página de manual](https://docs.brew.sh/Manpage). Opções de `brew cleanup`, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Verificado localmente: `brew help cleanup`, `brew --cache`, `du -sh`.
