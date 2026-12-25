---
title: O que fica para trás depois de apagar uma app de Mac
description: Arrastar uma app de Mac para o Lixo remove a app. Preferências, ficheiros de suporte, itens de início de sessão e um registo Homebrew podem ficar. Eis o que verificar primeiro.
date: 2026-12-10
updated: 2026-12-24
---

Arrastar uma app de Mac para o Lixo remove a app. [A Apple diz](https://support.apple.com/en-us/102610) que um desinstalador que veio com a app é melhor, porque também pode remover itens de início de sessão e ficheiros guardados noutro local. Sem um, ficam preferências, ficheiros de suporte e, por vezes, um registo de gestor de pacotes. Uma pasta que apenas partilha o nome da app pode pertencer a outra app.

## Arrastar uma app para o Lixo desinstala-a?

Saia primeiro da app. Se ela tiver um Desinstalador, ou um comando de desinstalação dentro da app, [a página da Apple](https://support.apple.com/en-us/102610) (atualizada a 8 de junho de 2026) diz para usar esse. É o caminho que conhece itens de início de sessão, extensões e dados guardados fora da app.

Se não houver desinstalador, arraste a app para o Lixo, ou escolha Ficheiro > Mover para Lixo. Isso remove a app. Não remove documentos que fez com ela, e não cancela uma subscrição comprada dentro dela. O espaço em disco volta quando esvaziar o Lixo, o que é um passo separado. Ainda pode repor a app até lá.

As apps de que o macOS precisa, incluindo Mail, Música e as outras que a Apple lista, não podem ser removidas desta forma. Também não pode nada na pasta System.

## Onde as apps de Mac deixam ficheiros?

O macOS espera que uma app guarde os seus ficheiros de trabalho fora da própria app, em `~/Library`. Depois de a app desaparecer, essas pastas continuam lá:

| Pasta | O que normalmente está nela | Antes de a remover |
| --- | --- | --- |
| `Caches` | Ficheiros que a app pode reconstruir | Razoável quando tiver a certeza de que não vai reinstalar amanhã |
| `Preferences` | Um `.plist` nomeado com o bundle id da app | As suas definições. Desaparecidas significa que a próxima instalação começa limpa |
| `Application Support` | Bases de dados, descargas e, por vezes, a única cópia do seu trabalho | Abra-a. Não remova a pasta porque o nome parece certo |
| `Containers` | Ficheiros privados de uma app com sandbox | Faça corresponder o bundle id, não um nome curto |
| `Group Containers` | Ficheiros partilhados por várias apps de um programador | Deixe-a se ainda usar alguma dessas apps |
| `LaunchAgents` | Um auxiliar que ainda pode arrancar ao iniciar sessão | A app desapareceu. O auxiliar pode não ter desaparecido |
| `Logs`, Estado de Aplicação Guardado | Pequenos ficheiros de diagnóstico e posições de janelas | Baixo risco. Ainda assim nomeie o ficheiro antes de ele se mover |

O bundle id é o nome fiável. O do Spotify é `com.spotify.client`, não «Spotify». Uma pesquisa pelo nome curto também encontrará pastas que apenas contêm essas letras.

## Um nome curto leva a app errada

O macOS não mantém uma lista de quais ficheiros pertencem a que app. Os correspondedores comparam nomes e bundle ids, e essa comparação falha de formas comuns.

Num [tópico de 18 de dezembro de 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) sobre qual desinstalador remove mais, alguém escreveu que remover o Zed, o editor, também tinha apanhado ficheiros do Zen, o navegador. Os nomes diferem por uma letra. Mais correspondências significam mais oportunidades de levar um vizinho.

O LightMac guarda um nível de confiança em cada resto e retém um ficheiro quando outra app instalada ainda o usa. Um ficheiro partilhado é mostrado. Não está marcado. Um contentor de grupo de que uma segunda app do mesmo programador ainda precisa é esse tipo de ficheiro.

## Porque continua o Homebrew a listar uma app que apaguei?

Se instalou a app com o Homebrew, arrastá-la para o Lixo deixa o registo do próprio Homebrew, normalmente em `Caskroom`. Enquanto essa pasta permanecer, `brew list --cask` continua a mostrar a app, e uma ligação no diretório bin pode apontar para um ficheiro que já não existe.

Esse registo pertence ao Lixo com a app só quando é só desta app. Se o cask também instalou uma app que ainda usa, o registo fica. O LightMac segue essa divisão. Oferece a pasta Caskroom quando o recibo, as ligações e o caminho da app nomeiam todos esta app e nada mais, e retém a pasta quando uma app irmã ainda está instalada. Não executa `brew uninstall --zap`. Esse comando apaga para sempre, além do Lixo, e além de ficheiros retidos porque outra app ainda precisava deles.

`brew list --cask` só lê. É a verificação, não a limpeza.

## O que verificar numa linha

Quatro perguntas, por ordem.

O caminho nomeia o bundle id desta app, ou uma pasta que é claramente só dela. Um nome curto, ou `Contents`, não chega.

Nenhuma outra app instalada usa a pasta. Contentores de grupo e uma segunda app do mesmo instalador falham nisto.

O ficheiro não é o seu trabalho a usar o nome da app. Uma base de dados dentro de Application Support pode ser a única cópia de uma biblioteca. Esse caso está em [O que um limpador de Mac nunca deve apagar](/pt/articles/what-a-mac-cleaner-must-never-delete/).

Vai para o Lixo, não diretamente para fora do disco. Esvazia o Lixo mais tarde, depois de as outras apps terem arrancado.

Os itens de início de sessão deixados para trás são os mesmos restos noutra lista. Como ver o que ainda arranca com o Mac está em [O que arranca com o seu Mac além da Apple](/pt/articles/what-starts-with-your-mac-besides-apple/).

## Fontes

- Apple, [Apagar ou desinstalar apps em Mac](https://support.apple.com/en-us/102610). Atualizado a 8 de junho de 2026. Use o próprio desinstalador da app quando ela tem um. Arrastar para o Lixo não remove documentos que criou, nem cancela uma subscrição.
- r/macapps, [qual desinstalador remove mais ficheiros, 18 de dezembro de 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Remover o Zed também apanhou o Zen.
