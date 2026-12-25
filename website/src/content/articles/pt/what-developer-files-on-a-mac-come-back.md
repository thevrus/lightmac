---
title: "Ficheiros de programador num Mac: o que pode apagar e o que volta"
description: DerivedData, simuladores, node_modules e imagens Docker voltam na sua maioria. Arquivos, volumes e um lockfile em falta não voltam. Eis a espera de cada um.
date: 2026-12-10
updated: 2026-12-18
---

A maioria das grandes pastas de programador num Mac volta. A pergunta útil é quanto tempo espera, e quais pastas não são uma cache. O DerivedData reconstrói na próxima compilação. Uma árvore `node_modules` volta a partir de um lockfile. Um arquivo Xcode não volta. Também não volta um volume Docker, nem um projeto sem lockfile.

## Posso apagar o DerivedData do Xcode?

Sim. `~/Library/Developer/Xcode/DerivedData` é saída de compilação: produtos compilados, o índice, registos e checkouts de pacotes. O seu código fonte, o seu histórico git e os seus arquivos não estão nele.

O Xcode 27 acrescentou um item de menu Apagar Derived Data. No [laboratório Xcode da WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), um espetador agradeceu à equipa por isso, depois de anos a apagar a pasta à mão. A resposta da equipa Xcode vale a pena guardar: ficar sem espaço em disco é um motivo real para o fazer, e também o é uma compilação emperrada. Também disseram que não acham que deva ter de o fazer. Apagá-lo é muitas vezes um contorno para um erro, seu ou deles, e se a mesma falha voltar deve enviar-lhes um relatório em vez de fazer disso um hábito.

Use esse menu para o projeto que tem aberto. Se limpar a pasta no Finder, saia primeiro do Xcode. A próxima compilação de cada projeto é uma compilação completa, e a indexação recomeça. Esse é todo o custo.

Se o projeto em si desapareceu, não há nada para reconstruir. O LightMac trata essa pasta DerivedData como lixo por esse motivo. Uma pasta cujo projeto ainda está em disco é o caso com a espera.

## Posso apagar o DeviceSupport de iOS e os Arquivos do Xcode?

DeviceSupport, sim. Arquivos, não. `~/Library/Developer/Xcode/iOS DeviceSupport` (e a pasta watchOS ao lado) guarda símbolos de depuração dos dispositivos que ligou. Volte a ligar o mesmo dispositivo e o Xcode copia-os outra vez. Isso é uma espera, não um ficheiro perdido.

Os arquivos são a outra pasta na mesma área, e não são uma cache. Um arquivo é uma compilação que exportou ou carregou. A nota do LightMac nessa linha é «Compilações que enviou; guarde as de que pode ainda precisar para depurar.» Deite uma fora só quando tiver a certeza de que nunca mais precisará dos símbolos dessa compilação. Nada a recria.

## Posso apagar simuladores iOS?

Só os que já não conseguem arrancar, salvo se souber o que está nos outros. Um dispositivo simulador, em `~/Library/Developer/CoreSimulator/Devices`, contém as apps e os dados que lá colocou. Isso está mais próximo de um telemóvel do que de uma cache. O LightMac deixa um simulador que ainda consegue arrancar para si escolher. Um que o simctl comunica como indisponível, cujo runtime não está instalado, nunca consegue arrancar. Esse é seguro tratar como frio.

Os próprios runtimes são grandes. Remova um que já não arranca do Xcode, ou com `simctl`, um runtime de cada vez. Não arraste a pasta CoreSimulator para o Lixo. Listar o que está instalado só lê:

```
xcrun simctl runtime list
```

## Posso apagar node_modules?

Sim, se o projeto tiver um lockfile. Uma pasta `node_modules` são as dependências instaladas de um projeto. [O npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) exige um `package-lock.json` (ou `npm-shrinkwrap.json`), remove o conteúdo existente de `node_modules` e instala exatamente o que o lockfile diz. Não escreverá um novo lockfile. Yarn, pnpm e Bun têm os seus próprios lockfiles e fazem o mesmo trabalho. A espera é a instalação, e precisa da rede na primeira vez em que os pacotes não estão já em cache.

Sem lockfile ao lado do projeto, nada pode repor essa árvore como estava. O LightMac não oferece essa pasta. Um projeto cujo lockfile tem alterações não confirmadas também fica para si. A lista de dependências é o seu próprio ecrã, com o seu próprio botão. A Limpeza com um clique só leva as pastas de um projeto quando nenhum ficheiro no projeto mudou durante 90 dias e nada o tem aberto. Os detalhes estão em [Posso apagar node_modules em projetos antigos?](/pt/folders/node-modules/).

A cache de descargas do gestor de pacotes é uma pasta diferente: a cache do npm, a do Yarn, a loja do pnpm. A próxima instalação volta a enchê-la. Apagar a cache não apaga o `node_modules` do projeto, e apagar `node_modules` não esvazia a cache. Dez cópias de uma árvore também podem partilhar blocos de disco, por isso um título que soma os seus tamanhos não é o espaço que recupera.

## Como libero espaço do Docker sem perder dados?

Imagens e cache de compilação voltam da próxima vez que fizer pull ou compilar. Volumes não. Contêm bases de dados e outros dados que criou dentro do Docker. `docker system df` mostra o que é recuperável. `docker system prune` remove contentores parados, redes não utilizadas, imagens pendentes e cache de compilação, e pede primeiro. Deixe os volumes fora desse comando.

O ficheiro de imagem de disco, `Docker.raw`, não é uma destas coisas. O Finder pode mostrar o seu tamanho máximo em vez dos bytes que usa, e apagá-lo deita fora cada imagem e contentor. Essa distinção está em [Porque o armazenamento do Mac continua cheio depois de apagar ficheiros](/pt/articles/why-mac-storage-numbers-disagree/). Sair do Docker quando terminar é a questão de velocidade, em [Porque é que o meu Mac está lento?](/pt/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Onde o Ollama guarda os modelos, e posso apagá-los?

[O Ollama guarda os modelos em `~/.ollama/models`](https://docs.ollama.com/faq) num Mac, salvo se `OLLAMA_MODELS` apontar para outro local. `ollama ls` lista-os. `ollama rm` remove um modelo. Use-o em vez de apagar ficheiros na pasta à mão. Os modelos voltam com `ollama pull`. São grandes, e não são registos. O LightMac não os coloca na limpeza com um clique.

O Hugging Face guarda a cache do hub em `~/.cache/huggingface/hub` por predefinição. A pasta acima dela, `~/.cache/huggingface`, é `HF_HOME`, e [o Hugging Face diz que essa pasta guarda o seu token e a cache.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) O ficheiro do token é `~/.cache/huggingface/token`. Apague um modelo da cache do hub, ou com `hf cache rm`. Deixe o ficheiro do token onde está.

## A espera, numa tabela

| O quê | Volta? | A espera |
| --- | --- | --- |
| DerivedData, projeto ainda em disco | Sim, próxima compilação | Uma compilação completa e um novo índice |
| DerivedData, projeto desaparecido | Nada para reconstruir | Nenhuma |
| Símbolos de suporte de dispositivos | Sim, da próxima vez que ligar esse dispositivo | A cópia que o Xcode faz |
| Arquivos | Não | Guarde qualquer compilação que ainda possa ter de depurar |
| Simulador que ainda consegue arrancar | Os dados nele são seus | A sua decisão |
| Simulador cujo runtime desapareceu | Só se reinstalar esse runtime | Uma descarga de vários gigabytes |
| `node_modules` com um lockfile | Sim | `npm ci`, ou o equivalente para Yarn, pnpm ou Bun |
| `node_modules` sem lockfile | Não | Deixe-o ficar |
| Cache npm, Yarn ou pnpm | Sim, próxima instalação | Uma descarga |
| Imagens Docker e cache de compilação | Sim, próximo pull ou compilação | A descarga ou a compilação |
| Volumes Docker | Não | Deixe-os ficar |
| Modelos Ollama ou Hugging Face | Sim, uma descarga | Muitas vezes longa. O token Hugging Face fica |

Cada pasta tem a sua própria página, com o caminho exato, os comandos e o que o LightMac faz com ela, em [Pastas](/pt/folders/).

Se uma linha diz que a pasta não volta, não pertence a uma limpeza com um clique. Os ficheiros que um limpador deve recusar mesmo quando ficam ao lado de uma cache estão em [O que um limpador de Mac nunca deve apagar](/pt/articles/what-a-mac-cleaner-must-never-delete/).

## Fontes

- Apple, [Laboratório de Grupo Xcode Tips and Tricks](https://developer.apple.com/videos/play/wwdc2026/8013/), sessão 8013 da WWDC26. O menu Apagar Derived Data, e porque a equipa Xcode preferia que não precisasse dele.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Exige um lockfile, remove o conteúdo existente de `node_modules`, não reescreve o lockfile.
- Ollama, [Perguntas Frequentes: onde os modelos são guardados](https://docs.ollama.com/faq). No macOS, `~/.ollama/models`.
- Hugging Face, [Variáveis de ambiente](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` guarda o token e a cache. Por predefinição `~/.cache/huggingface`.
- Docker Docs, [Perguntas Frequentes do Docker Desktop para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). O que `docker system prune` remove, e o que apagar a imagem de disco destrói.
