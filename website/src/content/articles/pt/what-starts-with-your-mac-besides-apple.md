---
title: O que arranca com o seu Mac além da Apple
description: Um primeiro minuto lento é muitas vezes apps que pediu para abrir. Eis como distinguir um item de início de sessão de um resto, e o que o LightMac não desativará.
date: 2026-12-10
updated: 2026-12-11
---

Um Mac lento durante o primeiro minuto e depois normal está muitas vezes ainda a abrir o que lhe disse para abrir. A Apple mantém duas listas: itens que abrem ao iniciar sessão, e apps autorizadas a trabalhar enquanto estão fechadas. Um terceiro conjunto, agentes de lançamento e daemons, nunca aparece em nenhuma das listas. Alguns deles são restos de apps que já apagou.

## Como vejo o que abre ao iniciar sessão num Mac?

Abra Definições do Sistema, Geral, [Itens de Início & Extensões](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).

Abrir ao Iniciar Sessão são apps, documentos, pastas e servidores que abrem quando inicia sessão. Remova um selecionando-o. A Atividade em Segundo Plano de Apps é o interruptor para o trabalho que uma app faz enquanto não está aberta, como verificar atualizações ou sincronizar. São trabalhos diferentes. Uma app pode estar ausente de Abrir ao Iniciar Sessão e ainda correr em segundo plano.

Para ver o Mac sem nenhuma delas, uma vez, [mantenha Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) enquanto clica em Iniciar Sessão, ou mantenha Shift durante a barra de progresso do arranque se nunca vir a janela de início de sessão. Largue Shift quando o ambiente de trabalho aparecer. Esse início de sessão salta a lista. Não a muda. Se esse início de sessão for rápido e o seguinte voltar a ser lento, a lista é a causa. O resto de um Mac lento, quando o disco não é o problema, está em [Porque é que o meu Mac está lento?](/pt/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Porque continua uma app apagada a arrancar ao iniciar sessão?

Apagar uma app nem sempre apaga o auxiliar que registou. O auxiliar é um pequeno plist. Os seus vivem em `~/Library/LaunchAgents`. Os de todos os utilizadores vivem em `/Library/LaunchAgents`. Os que arrancam com a máquina, como o sistema, vivem em `/Library/LaunchDaemons`.

Um resto é o caso em que o programa para onde esse plist aponta desapareceu, e a app em que estava não está instalada. Ainda pode ser-lhe pedido para arrancar. Não pode fazer o trabalho. Estes são os primeiros a desativar, depois a remover com o resto dessa app. Como os outros ficheiros da app sobrevivem ao Lixo está em [O que fica para trás depois de apagar uma app de Mac](/pt/articles/what-remains-after-you-delete-a-mac-app/).

Alguns plists arrancam outra vez sempre que param (`KeepAlive`), ou num temporizador, ou quando um ficheiro muda. Esses custam mais do que um item que corre uma vez ao iniciar sessão e sai. O registo diz qual. Leia-o antes de decidir que o item está inativo.

## O que o LightMac lista, e o que deixa para as Definições do Sistema

Arrancar com o seu Mac, dentro de O Meu Mac, lê as três pastas acima e salta tudo o que é da própria Apple. `/System/Library` nunca é lido. A lista é agrupada por app, restos primeiro. Cada linha diz o que é, quando corre e o caminho do registo.

Não desativa nada, e não apaga o plist. O botão único abre Itens de Início nas Definições do Sistema, que é onde o macOS lhe permite alterar a lista.

A própria lista de Itens de Início do macOS pede uma palavra-passe de administrador para ler. O LightMac nunca pede essa palavra-passe, por isso essa lista é nomeada como não lida, e usa as Definições do Sistema para ela. Os registos que as permissões de ficheiro mantêm fechados também são nomeados, e deixados em paz.

## O que não desativar

Os itens da própria Apple não estão na lista do LightMac, e não são a coisa com que experimentar. Um auxiliar cuja app ainda usa, e cujo trabalho reconhece (uma sincronização, uma ferramenta da barra de menus que abre todos os dias), fica. Desative um item que não reconhece, termine sessão e inicie de novo, e veja se lhe faz falta. Depois o seguinte. Uma pilha de interruptores virados de uma vez deixa-o incapaz de dizer qual o Mac precisava.

Se o programa já desapareceu, desativar o item não apaga o plist. Remover esse ficheiro pertence ao resto da app desinstalada, e vai para o Lixo, não diretamente para fora do disco.

## Fontes

- Apple, [Itens de Início & Extensões](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). Abrir ao Iniciar Sessão, e Atividade em Segundo Plano de Apps.
- Apple, [Abrir itens automaticamente ao iniciar sessão](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). A omissão com a tecla Shift dura um início de sessão.
