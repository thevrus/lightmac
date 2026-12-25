---
title: "Posso apagar a cache npm, pnpm e Yarn? Caminhos e comandos"
description: Sim. As caches npm, pnpm e Yarn só contêm descargas, por isso a próxima instalação obtém-nas outra vez. Eis os caminhos, os comandos certos, e porque _npx é diferente.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Sim para as caches de descarga. A próxima instalação obtém outra vez. ~/.npm/_npx é diferente, porque o npx executa ferramentas a partir dele.
comesBack: Uma descarga na próxima instalação, por isso precisa da rede uma vez para cada pacote que usa.
lightmac: A limpeza da app leva as caches de descarga npm, pnpm e Yarn, mesmo usadas recentemente. As ferramentas npx e a cache global Yarn Berry esperam por si.
measured: 65 MB em ~/.npm/_cacache, e 13 GB na loja pnpm (v3 5.3 GB, v10 148 MB, v11 7.7 GB), num dos nossos Macs em dezembro de 2026
---

Sim, pode apagar as caches npm, pnpm e Yarn. Contêm pacotes que o gestor transferiu, por isso o pior resultado é uma descarga na sua próxima instalação. Os seus projetos, as suas pastas `node_modules` e os seus lockfiles não estão nelas. A única pasta na mesma área que não é uma cache simples é `~/.npm/_npx`, tratada abaixo.

## Onde cada gestor de pacotes guarda a sua cache?

| Gestor | Caminho por predefinição no macOS | Pergunte à ferramenta |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

A [documentação](https://docs.npmjs.com/cli/v11/commands/npm-cache) do npm coloca a cache em `~/.npm` em sistemas POSIX, com os dados numa pasta chamada `_cacache`. A [definição de loja](https://pnpm.io/settings/store) do pnpm coloca-se por predefinição em `~/Library/pnpm/store` no macOS, salvo se `$PNPM_HOME` ou `$XDG_DATA_HOME` estiver definido. Se o seu caminho diferir, essas variáveis ou uma definição `storeDir` são o motivo. Pergunte à ferramenta, como na tabela, em vez de presumir.

## Como limpo a cache npm?

Execute `npm cache clean --force`. A documentação do npm chama à limpeza «tipicamente desnecessária», porque a cache se cura a si própria e os dados corrompidos são apagados e obtidos outra vez. A opção `--force` é necessária porque a cache só deve ser limpa para reclamar espaço em disco.

Para a verificar, execute `npm cache verify`. Funciona offline, remove dados que já não são necessários e verifica a integridade do que fica. Num dos nossos Macs, `~/.npm/_cacache` tinha 65 MB, por isso para muitas pessoas esta é a pequena.

## Como limpo a loja pnpm?

Execute `pnpm store prune`. Remove pacotes que nenhum projeto no sistema usa. A [documentação da loja](https://pnpm.io/cli/store) do pnpm diz que fazer prune não tem efeitos secundários nos seus projetos, e um pacote que removeu é transferido outra vez quando necessário. Também diz que o pnpm mantém versões antigas após uma atualização, por isso pacotes não utilizados acumulam até fazer prune.

O pnpm poupa disco ligando fisicamente cada ficheiro em `node_modules` a uma cópia na loja. Isso tem duas consequências. O `node_modules` de um projeto ocupa pouco espaço extra por si próprio. E um pacote a que qualquer projeto ainda liga não está não utilizado, por isso o prune deixa-o ficar.

Num dos nossos Macs, a loja tinha 13 GB, em três pastas nomeadas pela versão da loja: v3 com 5.3 GB, v10 com 148 MB e v11 com 7.7 GB. `pnpm store path` imprime a que o seu pnpm usa agora. Não encontrámos documentação pnpm que explique as pastas de versões antigas, por isso trate as outras duas como restos a verificar, não como provadamente seguras pelo prune. São dados de descarga como o resto, mas a forma de ter a certeza é `pnpm store path`, depois um olhar sobre o que mais está ao lado dela.

## Como limpo a cache Yarn?

No Yarn classic, `yarn cache clean` [limpa a cache global](https://classic.yarnpkg.com/en/docs/cli/cache), e o próximo `yarn install` volta a enchê-la. `yarn cache dir` imprime onde está e `yarn cache list` lista os pacotes nela. Também pode dar nomes de módulos para limpar só esses.

No Yarn Berry, o comando comporta-se de forma diferente. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) remove a cache por projeto por predefinição, `--mirror` remove o espelho global em vez disso, e `--all` remove ambas. Com `enableGlobalCache: true` por predefinição, o Yarn guarda [ficheiros de cache na sua pasta global](https://yarnpkg.com/configuration/yarnrc) em vez do projeto, e `globalFolder` define onde ela está. Execute `yarn install` depois de a limpar.

## Porque é ~/.npm/_npx diferente?

Não é uma cache de descarga no mesmo sentido. O `npx` instala uma ferramenta lá e executa-a a partir dessa pasta. Servidores MCP que arrancam com `npx` são um exemplo. Se apagar a pasta enquanto um está a correr, essa ferramenta perde os seus módulos. O npm tem os seus próprios comandos para ela: `npm cache npx ls` lista as entradas, `npm cache npx rm` remove algumas ou todas, e `npm cache npx info` mostra uma. Saia primeiro das ferramentas que a usam.

## O que o LightMac faz com estas caches

A cache npm (`~/.npm/_cacache` e `_prebuilds`), a loja pnpm e a sua cache de metadados, as instalações pnpm `dlx` e a cache Yarn classic são caches de descarga que a limpeza da app leva, mesmo usadas recentemente. O comando `clm` espera até estarem sem uso há 3 dias. `~/.npm/_npx` e a cache global Yarn Berry (`~/.yarn/berry/cache`) estão marcados como revisão, por isso esperam por si. Tudo o que o LightMac remove vai para o Lixo, e Anular repõe-o. A lista está em [O que o LightMac limpa](/pt/safety/).

Relacionado: as pastas de projeto que estas caches alimentam estão na [página node_modules](/pt/folders/node-modules/), e as outras caches de pacotes estão na [cache do Homebrew](/pt/folders/homebrew-cache/) e em [Gradle, Cargo e Maven](/pt/folders/gradle-cargo-maven-caches/). A espera de cada uma está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- npm, [cache npm](https://docs.npmjs.com/cli/v11/commands/npm-cache). Localização, `clean --force`, `verify`, subcomandos `npx`, autocura.
- pnpm, [loja pnpm](https://pnpm.io/cli/store) e [definições da loja](https://pnpm.io/settings/store). `store path`, `store prune`, `storeDir` por predefinição.
- pnpm, [Estrutura de node_modules com ligações simbólicas](https://pnpm.io/symlinked-node-modules-structure). Ligações físicas para a loja.
- Yarn classic, [cache yarn](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) e [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Verificado localmente: `npm cache --help`, `du -sh`.
