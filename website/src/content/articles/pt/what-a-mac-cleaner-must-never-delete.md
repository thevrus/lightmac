---
title: O que um limpador de Mac nunca deve apagar
description: Um limpador de Mac deve nomear cada ficheiro, dizer quem é o dono e movê-lo para o Lixo. Fotografias, chaves, correio e uma base de dados disfarçada de cache ficam.
date: 2026-12-10
updated: 2026-12-24
---

Fotografias, correio, chaves e lojas de palavras-passe não são lixo. Uma pasta chamada Cache não é uma cache quando contém uma base de dados. O teste é aborrecido: o limpador tem de nomear o ficheiro e dizer quem é o dono. Um valor em gigabytes sem um caminho ao lado não é razão para apagar nada. Os ficheiros removidos vão para o Lixo.

## Ficheiros que um limpador tem de recusar

O próprio guia de armazenamento da Apple traça a linha. Os Dados do Sistema são uma linha residual: registos, caches, ficheiros de memória virtual, tipos de letra, ficheiros de suporte de apps, plug-ins. [Não pode gerir essa categoria.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Gere os seus próprios ficheiros no Finder, ou na app que os criou. Um limpador que oferece «Dados do Sistema» como um bloco único já marcado já passou essa linha, porque não lhe pode dizer que ficheiro significa. O mapa dessa linha está em [O que são os Dados do Sistema no seu Mac e como reduzi-los](/pt/articles/what-system-data-on-your-mac-is-made-of/).

O Lixo é uma regra diferente, do artigo de armazenamento da Apple e não do parágrafo dos Dados do Sistema. Mover um ficheiro para lá [não liberta o espaço](https://support.apple.com/en-us/102624) até o esvaziar. Aborrecido, se queria os gigabytes agora. É também por isso que pode repor o ficheiro. Uma ferramenta que apaga diretamente pode afirmar o espaço de imediato, e depois não há nada para restaurar.

Estes ficam, mesmo que uma análise os tenha encontrado. A lista é a que a proteção de remoção do LightMac usa. É verificada quando o plano é feito, e outra vez imediatamente antes de qualquer coisa se mover. Se o ficheiro mudou entre as duas, fica. Se a lista de ficheiros abertos não puder ser lida, nada se move.

| Deixe isto em paz | Porquê |
| --- | --- |
| Documentos, Ambiente de Trabalho, Imagens, Música, Filmes, Pública | Estes são os seus ficheiros. Um limpador que os oferece está apontado à coisa errada. |
| Bibliotecas de Fotos, Música, TV e iMovie, onde quer que estejam | Uma `.photoslibrary` é a biblioteca, mesmo que não esteja dentro de Imagens. |
| Mail, Mensagens, calendários, contactos e dados de conta | Vivem em `~/Library` e parecem técnicos. São o correio e as mensagens. |
| Chaves, `~/.ssh`, `~/.gnupg`, lojas de palavras-passe, `~/.aws`, `~/.kube` | É assim que inicia sessão. Perder isto não é reconstruir uma cache. |
| Cópias de segurança de iPhone e iPad | `~/Library/Application Support/MobileSync` é uma cópia do telemóvel. |
| iCloud Drive e Armazenamento na Nuvem | Estas pastas são o que o macOS está a sincronizar. |
| Perfis de navegador | Histórico, inícios de sessão guardados, marcadores. Dentro deles, só as pastas que são de facto caches (Cache, Code Cache, GPUCache e a cache de service worker) fazem parte do jogo. |
| O Lixo | Esvaziá-lo é uma decisão separada. Uma limpeza não tem de a tomar. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | Isso é o macOS. |

Tudo o que está fora da sua pasta pessoal, incluindo `/Library` e `/Applications`, também fica fora de uma limpeza com um clique. A única exceção são os seus próprios ficheiros temporários, que o macOS guarda em `/var/folders`. Desinstalar uma app é outro trabalho, e ainda tem de nomear cada resto.

## É seguro apagar ~/Library/Caches?

Sim, para uma app que não está a correr. `~/Library/Caches` é mesmo uma cache. A Apple trata-a assim, e pressupõe-se que uma app sobreviva a perdê-la. O primeiro arranque depois é mais lento. Esse é todo o custo. Trocou espaço em disco por uma espera. A página da Apple sobre um Mac lento lista um disco cheio, memória, uma app que não cabe na máquina, apps deixadas a correr e o Utilitário de Disco. [Um limpador não está na lista.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` é diferente. As apps guardam bases de dados lá. Uma pasta com «Cache» no nome, ao lado de um ficheiro SQLite, um ficheiro Realm, uma base de dados KeePass (`.kdbx`), ou uma tabela LevelDB (`.ldb`, que é como muitas apps Electron guardam os seus próprios dados), não é seguro varrer por causa do nome.

O LightMac deixa essa pasta para si decidir. É mostrada. Não está marcada. Se a análise não conseguir ler a pasta inteira, ou a pasta for demasiado grande para terminar de verificar, acontece o mesmo: fica desmarcada. Adivinhar «provavelmente seguro» é como uma loja de correio ou um histórico de conversas é chamado lixo.

As imagens de disco e os pacotes de instalador recebem o mesmo tratamento quando ficam fora de `~/Library`: `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw` e o resto. Um pacote pode ser uma descarga que pode obter outra vez. Também pode ser a única cópia de algo que compilou. A limpeza com um clique não pode escolher.

Mais duas que as pessoas encontram num Mac de programador, e que não pertencem a esse mesmo clique. Uma pasta de projeto com alterações git não confirmadas fica para si escolher. O mesmo acontece com modelos locais de IA (Ollama, LM Studio, uma cache Hugging Face). São grandes, podem ser transferidos outra vez, e continuam a não ser registos. Árvores antigas de `node_modules` são uma lista separada, com o seu próprio botão, porque um lockfile em falta significa que podem não voltar.

## Como sei se um limpador de Mac é seguro?

Olhe para uma linha.

Um caminho que reconhece é um começo. Um motivo é a linha seguinte: cache que volta a crescer, instalador de uma app que já tem, resto de uma app que já foi. «Lixo de sistema» e «200 GB de tralha» não são motivos. São a categoria que a Apple já lhe disse para não gerir como categoria.

Nada nessa lista devia ser marcado por si se perdê-lo custasse dados reais. Registos, ficheiros temporários e caches sem nada para reconstruir podem ser. Ficheiros que ainda pode querer não podem. A limpeza com um clique do LightMac remove os itens sem uso, e a app também assinala as caches usadas recentemente que voltam sozinhas. Os itens de revisão estão numa segunda lista. Abre-a. Marca-os. O botão que já premou não os inclui.

Depois olhe para onde o ficheiro vai. O Lixo, com uma forma de o repor, é o mínimo.

Limpar uma cache real devolve-lhe espaço em disco. A app passa então tempo a construir essa cache outra vez. Não torna o Mac mais rápido. Se a máquina está lenta e o disco está meio vazio, a causa é uma das verificações em [Porque é que o meu Mac está lento?](/pt/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Fontes

- Apple, [Alterar as definições de Armazenamento em Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Os Dados do Sistema «não podem ser geridos» como categoria.
- Apple, [Libertar espaço de armazenamento em Mac](https://support.apple.com/en-us/102624). Atualizado a 16 de outubro de 2026. O Lixo guarda os bytes até o esvaziar.
- Apple, [Se o seu Mac estiver lento](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
