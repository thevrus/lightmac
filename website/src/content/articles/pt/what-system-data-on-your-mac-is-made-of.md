---
title: O que são os Dados do Sistema no seu Mac e como reduzi-los
description: Os Dados do Sistema são a linha residual num Mac, não uma pasta que pode esvaziar. Eis o mapa do que está de facto nela, e que parte pode tocar.
date: 2026-12-10
updated: 2026-12-11
---

Os Dados do Sistema são a linha residual, e reduzi-los um ficheiro de cada vez. [A Apple diz que não pode gerir essa categoria como categoria.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Contém registos, caches, ficheiros de memória virtual, tipos de letra, plug-ins e suporte de apps. O tamanho muda com o estado do Mac. Trata das pastas reais dentro dela. Um limpador que marca a linha inteira de uma vez não sabe que ficheiro significa.

## O que são os Dados do Sistema num Mac?

[O artigo de armazenamento da Apple](https://support.apple.com/en-us/102624) chama Dados do Sistema, por vezes rotulados Outros, ao espaço usado por ficheiros da Apple e de terceiros que não cabem em Applications, Documentos, Fotografias ou nas outras linhas nomeadas. A categoria é uma medição. Não é uma pasta no Finder com esse nome.

O ecrã O Meu Mac do LightMac, O que são os Dados do Sistema?, mede as pastas abaixo neste Mac. Não remove nada. A limpeza com um clique continua a levar apenas itens de lixo, frios e inativos, cada um com um caminho.

| O que caiu na linha | Quem deve tocar-lhe | Onde está o detalhe |
| --- | --- | --- |
| Caches e registos | Você, depois de saber que a app os reconstrói | Abaixo, e a página de programador para pastas de compilação |
| O Lixo, espaço purgável, snapshots locais | Maioritariamente o macOS. Você esvazia o Lixo | [Porque o armazenamento do Mac continua cheio depois de apagar ficheiros](/pt/articles/why-mac-storage-numbers-disagree/) |
| Cópias de segurança de iPhone e iPad | Você, a partir da lista de cópias do Finder, não pelo nome da pasta | Abaixo |
| Docker, Xcode, simuladores, pastas de pacotes | Você, sabendo o que volta | [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/) |
| Ficheiros de suporte de apps que já removeu | Você, correspondidos pelo bundle id | [O que fica para trás depois de apagar uma app de Mac](/pt/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, swap, pastas pessoais de outros utilizadores | Deixe-os em paz | Abaixo |

## É seguro apagar caches e registos?

Sim para `~/Library/Caches` e `~/Library/Logs`. Não para Application Support. `~/Library/Caches` e `~/Library/Logs` são o conteúdo comum desta linha. Pressupõe-se que uma app sobreviva a perder uma cache. O próximo arranque é mais lento enquanto ela reconstrói. Essa troca é espaço em disco por uma espera, e não torna o Mac mais rápido. Quando um Mac lento e um disco cheio são problemas diferentes está em [Porque é que o meu Mac está lento?](/pt/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support é arquivado na mesma linha vaga e não é uma cache. Uma base de dados lá dentro pode ser a única cópia do seu correio, das suas conversas ou de uma biblioteca. Esses ficam. A lista está em [O que um limpador de Mac nunca deve apagar](/pt/articles/what-a-mac-cleaner-must-never-delete/).

## Snapshots, o Lixo e espaço que está ao mesmo tempo livre e usado

Três coisas inflam esta linha sem serem uma pilha de lixo que possa arrastar.

Os ficheiros no Lixo continuam a contar até esvaziar. Os snapshots locais do Time Machine são contados como armazenamento disponível, e a Apple apaga-os quando envelhecem ou quando algo precisa do espaço. O espaço purgável pode aparecer ao mesmo tempo como usado e disponível. Os mesmos bytes, duas respostas.

Nada disso se corrige apagando uma pasta chamada Dados do Sistema, porque não há nenhuma. Os números separados, e a forma da própria Apple de eliminar snapshots locais, estão em [Porque o armazenamento do Mac continua cheio depois de apagar ficheiros](/pt/articles/why-mac-storage-numbers-disagree/).

## Como apago cópias antigas de iPhone num Mac?

O Finder guarda as cópias de segurança em `~/Library/Application Support/MobileSync/Backup/`. [A página da Apple](https://support.apple.com/en-us/108809), atualizada a 20 de outubro de 2026, diz-lhe para abrir essa pasta a partir de Ir > Ir para Pasta. Cada cópia é um diretório nomeado com um identificador longo, não o nome do telemóvel. É por isso que não escolhe uma no Finder e a deita fora.

Ligue o dispositivo, selecione-o na barra lateral do Finder, abra Geral e clique em Gerir Cópias. A lista mostra o dispositivo e a data. Apague, ou arquive se quiser evitar que essa cópia seja substituída. A Apple diz que uma cópia apagada não pode ser recuperada. Apagá-la não remove nada do próprio telemóvel.

Uma cópia de um telemóvel que já não tem, e cujos dados vivem no telemóvel que usa agora, é a que está a usar esta linha para nada. A cópia mais recente de um telemóvel que ainda usa é a que guarda, salvo se o iCloud já tiver uma cópia atual.

## Docker, Xcode e as apps que removeu

DerivedData, símbolos de dispositivos, runtimes de simulador, `node_modules` e a imagem de disco do Docker são grandes o suficiente para dominarem os Dados do Sistema num Mac de programador. Não são um único tipo de ficheiro. Alguns reconstróem na próxima compilação. Arquivos, volumes Docker e um projeto sem lockfile não. Essa divisão é [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

Ficheiros de suporte, auxiliares de início de sessão e um registo Homebrew podem ficar aqui depois de a própria app estar no Lixo. Faça-os corresponder pelo bundle id, e deixe uma pasta que outra app instalada ainda usa. Essa verificação é [O que fica para trás depois de apagar uma app de Mac](/pt/articles/what-remains-after-you-delete-a-mac-app/).

## O que deixa em paz

`/System` é o macOS. Swap e a imagem de suspensão são os ficheiros de memória virtual que a Apple inclui nesta categoria. Existem porque o Mac está a correr. Removê-los não é uma limpeza, e um limpador que os oferece está apontado à coisa errada.

As pastas pessoais de outros utilizadores são ficheiros deles. Tipos de letra que instalou propositadamente são seus. Um plug-in que uma app que ainda usa carrega ao arrancar é dessa app, mesmo que a barra de armazenamento o tenha arquivado em Dados do Sistema.

## Porque cresceram os Dados do Sistema depois de uma atualização do macOS?

As pessoas relatam os Dados do Sistema a saltar logo após uma atualização, em tópicos da Comunidade Apple como [700 GB após a atualização Tahoe 26.2](https://discussions.apple.com/thread/256239409) e [150 GB](https://discussions.apple.com/thread/256265577). Duas coisas que a Apple documenta acontecem nesse momento. O Time Machine [faz um snapshot local antes de uma atualização do macOS](https://support.apple.com/en-us/102154), e ele fica no disco até o Time Machine o remover. O Spotlight [volta a indexar após uma atualização de software](https://support.apple.com/en-us/102321), o que, com muitos dados, pode demorar horas ou dias. A Apple não diz que nenhum dos dois explica um salto desse tamanho.

Dê um dia ao Mac ligado à corrente e leia a barra outra vez. Se continuar grande, `tmutil listlocalsnapshots /` mostra se há snapshots. Só lê. Os passos da Apple para os eliminar estão em [Porque o armazenamento do Mac continua cheio depois de apagar ficheiros](/pt/articles/why-mac-storage-numbers-disagree/).

## Porque o número muda quando não apagou nada

A Apple diz que a categoria varia com o estado atual do Mac. Um reinício elimina ficheiros temporários. [Arrancar em modo seguro](https://support.apple.com/en-us/102624) limpa algumas caches do sistema, que são criadas outra vez à medida que trabalha. Os snapshots envelhecem por si próprios. A barra pode encolher sem nenhum limpador envolvido, e pode voltar a crescer no mesmo dia porque uma app reconstruiu uma cache ou o Time Machine fez outro snapshot.

Se o número for grande, abra a linha que corresponde à tabela. Mude essa única coisa. Leia a barra outra vez depois de ter tido tempo para recontar. A recontagem não é instantânea, e uma segunda passagem nos «Dados do Sistema» como um único botão não o tornará instantâneo.

## Fontes

- Apple, [Alterar as definições de Armazenamento em Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Os Dados do Sistema não podem ser geridos como categoria. Incluem registos, caches, ficheiros de MF, tipos de letra, suporte de apps e plug-ins, e mudam com o estado do Mac.
- Apple, [Libertar espaço de armazenamento em Mac](https://support.apple.com/en-us/102624). Atualizado a 16 de outubro de 2026. Os Dados do Sistema (ou Outros) são tudo o que não pertence a uma categoria mais específica. O modo seguro limpa algumas caches do sistema.
- Apple, [Acerca de snapshots locais do Time Machine](https://support.apple.com/en-us/102154). Atualizado a 6 de julho de 2026. É feito um snapshot antes de uma atualização do macOS.
- Apple, [Acerca da indexação do Spotlight](https://support.apple.com/en-us/102321). Atualizado a 25 de agosto de 2026. A indexação volta a correr após uma atualização de software.
- Comunidade Apple, [Dados do Sistema 700 GB após atualização Tahoe 26.2](https://discussions.apple.com/thread/256239409) e [Como corrigir Dados do Sistema a ocupar 150 GB?](https://discussions.apple.com/thread/256265577). Relatos individuais, não um inquérito.
- Apple, [Localizar e gerir cópias de segurança do seu iPhone, iPad e iPod touch](https://support.apple.com/en-us/108809). Atualizado a 20 de outubro de 2026. O caminho MobileSync, e apagar uma cópia a partir do Finder. Uma cópia apagada não pode ser recuperada.
