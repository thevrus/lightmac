---
title: "Posso apagar node_modules em projetos antigos? Verificação de lockfile primeiro"
description: Sim, se o projeto tiver um lockfile. npm ci ou o seu gestor de pacotes instala a mesma árvore outra vez. Sem um lockfile, nada a pode restaurar exatamente.
date: 2026-12-18
path: <project>/node_modules
safe: Sim quando um lockfile está ao lado dele. Sem um lockfile, as mesmas versões não podem ser restauradas, por isso deixe-o ficar.
comesBack: Na próxima instalação, a partir do lockfile. Precisa da rede salvo se a cache do gestor de pacotes tiver os pacotes.
lightmac: Listado no seu próprio ecrã. A Limpeza com um clique só o leva quando nenhum ficheiro no projeto mudou durante 90 dias, nada tem o projeto aberto, e um lockfile o pode recriar.
---

Sim, pode apagar `node_modules` num projeto que não toca há algum tempo, desde que um lockfile esteja ao lado dele. A pasta contém as dependências instaladas de um projeto. O lockfile regista exatamente quais versões eram. Com `package.json` e o lockfile, uma instalação reconstrói a mesma árvore. Sem o lockfile, não pode.

## É seguro apagar node_modules?

É seguro quando o projeto tem `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` ou `yarn.lock`. O seu código fonte não está em `node_modules`. Verifique três coisas primeiro:

1. O lockfile existe e está na pasta do projeto, não só numa pasta pai.
2. Não editou ficheiros dentro de `node_modules`. Um patch feito lá à mão perde-se.
3. O lockfile não tem alterações não confirmadas. Se tiver, a próxima instalação pode não corresponder à árvore que está a apagar.

## Como recupero node_modules?

Com npm, execute `npm ci`. A sua [documentação](https://docs.npmjs.com/cli/v11/commands/npm-ci) diz que precisa de um `package-lock.json` ou `npm-shrinkwrap.json` existente, remove um `node_modules` que já lá esteja, e sai com um erro se o lockfile e o `package.json` discordarem, em vez de reescrever o lockfile. pnpm e Yarn leem os seus próprios lockfiles e instalam a partir deles da mesma forma.

Os pacotes vêm da cache de descargas do gestor quando estão nela, e da rede quando não estão. Se limpou também essa cache, a primeira instalação é uma descarga completa. Ambas as pastas estão na [página de caches npm, pnpm e Yarn](/pt/folders/npm-pnpm-yarn-caches/).

## Como encontro pastas node_modules no meu Mac?

Este comando só lê. Lista cada pasta `node_modules` sob um diretório sem entrar nelas:

```
find ~/Developer -name node_modules -type d -prune
```

Substitua `~/Developer` pelo local onde vivem os seus projetos. Para ver tamanhos, passe a lista para `du`:

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Analisar toda a sua pasta pessoal desta forma é lento. Comece pela pasta onde guarda código.

## Porque somam muitas pastas node_modules menos do que os seus tamanhos?

Com pnpm, os ficheiros em `node_modules` são ligações físicas para uma cópia na loja. A [documentação](https://pnpm.io/symlinked-node-modules-structure) do pnpm diz que cada ficheiro de cada pacote dentro de `node_modules` é uma ligação física para a loja endereçável por conteúdo, e as ligações simbólicas só constroem o grafo de dependências. Dois projetos com o mesmo pacote partilham os blocos de disco. Por isso apagar o `node_modules` de um projeto pnpm liberta pouco, e os números numa listagem podem somar mais do que recupera.

npm e Yarn classic copiam ficheiros, por isso a pasta de cada projeto ocupa o seu próprio espaço. É por isso que projetos npm antigos são os grandes.

| Caso | Apagá-la? | O que volta |
| --- | --- | --- |
| Lockfile, sem edições locais | Sim | As mesmas versões, na próxima instalação |
| Sem lockfile | Deixe-a ficar | Uma nova instalação pode escolher versões mais recentes |
| Lockfile com alterações não confirmadas | Olhe primeiro | O que o lockfile editado disser |
| Projeto pnpm | Liberta pouco | Ligações para a loja, de volta em segundos |

## O que o LightMac faz com node_modules

O LightMac lista pastas de dependências no seu próprio ecrã, com o seu próprio botão. A Limpeza com um clique só leva as pastas de um projeto quando todas estas condições se verificam: nenhum ficheiro no projeto mudou durante 90 dias, nada tem o projeto aberto (um editor, um terminal, um `node` a correr), um lockfile as pode recriar, e nada seu está dentro. Um projeto sem lockfile nunca é oferecido, e um cujo lockfile tem alterações não confirmadas fica para si. Remover dependências nunca toca no seu código fonte. O que o LightMac remove vai para o Lixo, e Anular repõe-o. Veja [O que o LightMac limpa](/pt/safety/).

As caches próprias dos gestores de pacotes são separadas, e limpas separadamente: [caches npm, pnpm e Yarn](/pt/folders/npm-pnpm-yarn-caches/). Outra cache que enche enquanto trabalha é a [do Homebrew](/pt/folders/homebrew-cache/). A espera de cada uma está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Exige um lockfile, remove o `node_modules` existente, dá erro numa discrepância.
- pnpm, [Estrutura de node_modules com ligações simbólicas](https://pnpm.io/symlinked-node-modules-structure). Ficheiros são ligações físicas para a loja.
