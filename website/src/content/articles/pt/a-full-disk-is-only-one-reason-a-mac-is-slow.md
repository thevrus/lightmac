---
title: Porque é que o meu Mac está lento? Um disco cheio é apenas um dos motivos
description: Um Mac lento tem uma lista de causas, e um limpador não está nela. Como distinguir um disco cheio da pressão de memória, dos itens de início de sessão, do Spotlight e de uma máquina virtual.
date: 2026-12-10
updated: 2026-12-11
---

A Apple indica cinco motivos pelos quais um Mac funciona devagar. Um limpador não está entre eles. Pouco espaço no disco de arranque, uma app que precisa de mais memória, uma app que não cabe neste Mac, apps deixadas abertas, ou um problema com o disco. Limpar uma cache devolve espaço em disco. A app reconstrói a cache da próxima vez que abre.

## Qual verificação corresponde ao abrandamento

Faça uma coisa que possa repetir: abra o mesmo projeto, alterne entre as mesmas apps, carregue o mesmo ficheiro. Depois faça corresponder o que vê.

| O que nota | Onde olhar | O que a Apple diz para fazer |
| --- | --- | --- |
| O armazenamento está quase cheio, e guardar ou instalar bloqueia | Definições do Sistema, Geral, Armazenamento | Mover ficheiros para outro disco, ou apagar ficheiros de que já não precisa |
| Alternar entre apps engasga, e o gráfico Memória está amarelo ou vermelho | Monitor de Atividade, Memória | Sair de uma app que não está a usar. Vermelho significa que o Mac precisa de mais RAM |
| O primeiro minuto depois do início de sessão é a parte lenta | Itens de Início & Extensões | Desativar os itens que não quer. Manter Shift uma vez para iniciar sessão sem eles |
| O Spotlight diz A indexar, e as ventoinhas ou o disco continuam ocupados | A janela do Spotlight (Command-Espaço) | Deixá-lo. Num disco grande isto pode demorar horas, ou dias |
| Um programa está ocupado, e o Docker ou outra máquina virtual está aberto | Monitor de Atividade, CPU | Sair desse programa quando terminar de o usar |

As linhas abaixo são essas verificações, com a parte que um limpador não consegue ver.

## Um disco cheio abranda um Mac?

Sim, quando o disco de arranque está quase cheio. [A Apple coloca o disco de arranque em primeiro lugar.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) Se não tiver espaço livre suficiente, mova ficheiros para outro local e apague o de que já não precisa. As definições de Armazenamento também podem oferecer guardar ficheiros no iCloud e apontar para ficheiros grandes. A Apple não publica uma percentagem que conte como «suficiente». Um disco de 256 GB e um disco de 2 TB não são o mesmo problema à mesma percentagem de ocupação.

Este é o único ponto onde espaço e velocidade se encontram. [A memória virtual (swap) é espaço no disco de arranque](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) usado para mover dados para fora da RAM e de volta. Um Mac com pouca memória e pouco espaço em disco não tem onde colocar esses dados. Libertar espaço nessa altura acelera mesmo a máquina, porque a restrição era o disco.

Esvazie o Lixo se contar com esses bytes. Até o fazer, [continuam a ser usados.](https://support.apple.com/en-us/102624) O que não apagar enquanto liberta esse espaço está em [O que um limpador de Mac nunca deve apagar](/pt/articles/what-a-mac-cleaner-must-never-delete/).

## Libertar RAM torna um Mac mais rápido?

Não. A Apple diz que memória livre não torna, por si só, um Mac mais rápido. Abra o Monitor de Atividade, clique em Memória e leia o gráfico na parte inferior antes de qualquer outro valor. [A leitura da Apple:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Verde: o Mac está a usar a RAM de forma eficiente.
- Amarelo: poderá, com o tempo, precisar de mais RAM.
- Vermelho: precisa de mais RAM.

O mesmo guia diz que memória livre ou não utilizada não torna, por si só, o computador mais rápido. O macOS obtém desempenho usando a memória que tem. Os Ficheiros em Cache são ficheiros guardados em memória de outra forma não utilizada para que reabrir uma app seja mais rápido. Ficam até algo os substituir.

Uma utilidade que «liberta RAM» está a deitar fora esses ficheiros em cache. O número sobe. O próximo arranque paga o custo que a Apple tentava evitar. Saia da app que é realmente grande. Se a pressão se mantiver vermelha para o trabalho que faz todos os dias, o Mac precisa de mais memória, ou de menos trabalho em simultâneo. Em Apple silicon, em geral, não pode adicionar RAM depois. A página da Apple diz para manter Option, abrir Informação do Sistema, clicar em Memória e ler Memória Atualizável.

O ecrã O Meu Mac do LightMac usa o mesmo sinal do kernel, em três palavras. Normal: espaço de sobra para as apps abertas. Ocupado: o macOS está a apertar a memória para acompanhar, e ainda não há nada a fazer. Apertado: as apps podem abrandar, e fechar algumas ajuda. Não esvazia a memória por si.

## Porque é que o meu Mac está lento logo após o início de sessão?

Um Mac lento durante o primeiro minuto e depois normal está muitas vezes ainda a abrir o que lhe pediu para abrir. Os itens de início de sessão são apps, documentos, pastas e servidores. A Atividade em Segundo Plano de Apps é a lista de apps autorizadas a trabalhar enquanto não estão abertas: a verificar atualizações, a sincronizar.

As duas listas estão em Definições do Sistema, Geral, [Itens de Início & Extensões.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Remova um item de início de sessão selecionando-o e clicando no botão de remoção. Para testar um início de sessão sem nenhum deles, [mantenha Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) enquanto clica em Iniciar Sessão, ou mantenha Shift durante a barra de progresso do arranque se nunca vir a janela de início de sessão. Largue Shift quando o ambiente de trabalho aparecer. Essa omissão vale para um início de sessão. Não muda a lista. Agentes de lançamento, daemons e restos de apps apagadas são uma lista separada, em [O que arranca com o seu Mac além da Apple](/pt/articles/what-starts-with-your-mac-besides-apple/).

O LightMac pode mostrar o que arranca com o Mac, incluindo restos de apps que já removeu. A lista é só de leitura. Desativar um item continua a ser esse ecrã das Definições do Sistema.

## A indexação do Spotlight está a abrandar o meu Mac?

O Spotlight constrói um índice privado no Mac. [A página da Apple](https://support.apple.com/en-us/102321), atualizada a 25 de agosto de 2026, diz que a indexação corre quando configura o Mac pela primeira vez, após uma atualização de software e à medida que os dados mudam: uma nova app, novo correio, novas mensagens. Com muitos dados, pode demorar horas, ou dias. As atualizações seguintes são mais rápidas. Termina mais depressa quando não está a usar o Mac, ele está ligado à corrente e está em Wi-Fi ou Ethernet.

Enquanto isso acontece, prima Command-Espaço. Uma linha de indexação no topo da janela do Spotlight significa que este é o trabalho. Deixe-o.

Uma pasta que muda o dia todo mantém o índice a atualizar, porque a Apple diz que o índice atualiza à medida que os dados mudam. A saída de compilação e as pastas de dependências são esse tipo de pasta. O que volta, e o que não volta, está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/). O abrandamento pertence ao trabalho que os reescreve, não a uma cache que pode deitar fora.

Os primeiros minutos após o início de sessão são fáceis de interpretar mal. Howard Oakley registou os processos do Spotlight durante cerca de 11 minutos após o início de sessão num Mac mini M4 Pro com macOS 26.2, a 10 de fevereiro de 2026, e encontrou o período ocupado sobretudo nos núcleos de eficiência, com as análises diárias do XProtect e uma cópia de segurança inicial do Time Machine na mesma janela. [As notas dele estão aqui.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) Uma explosão de `mdworker` logo após iniciar sessão não é, por si só, um índice avariado.

## O Docker abranda um Mac?

Pode, enquanto a sua máquina virtual estiver a correr. O Docker Desktop num Mac executa contentores dentro de uma máquina virtual Linux. [As suas definições](https://docs.docker.com/desktop/settings-and-maintenance/settings/) colocam essa MF, por predefinição, com metade da memória do Mac. O Monitor de Atividade mostra então um processo para todo o convidado. Não vê a base de dados dentro dele como uma linha própria.

[O Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) está ativado por predefinição. Depois de nenhum contentor ter corrido durante um período (5 minutos, salvo se o tiver mudado), o Docker para a MF. O Docker diz que isto reduz o uso de CPU e memória do anfitrião em 2 GB ou mais. Um ícone de lua no ícone de estado do Docker significa que a MF está parada. Comandos que arrancam um contentor acordam-na, e o primeiro demora cerca de 3 a 10 segundos.

Se o Resource Saver estiver desativado, ou um contentor ainda estiver a correr, a MF mantém-se ativa e o Mac gasta essa memória quer esteja ou não a olhar para o Docker. Saia do Docker Desktop quando o trabalho terminar. Essa é a correção de velocidade. Apagar a imagem de disco do Docker é um ato diferente e destrutivo: [as Perguntas Frequentes do Docker para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) dizem que baixar o tamanho máximo da imagem de disco apaga a imagem e, com ela, todos os contentores e imagens. Outras ferramentas também comunicam o tamanho máximo desse ficheiro, não o espaço que está a usar. Como esses números de armazenamento se separam está em [Porque os números de armazenamento do Mac continuam cheios depois de apagar ficheiros](/pt/articles/why-mac-storage-numbers-disagree/).

## Limpar um Mac torna-o mais rápido?

Só quando o disco estava demasiado cheio. Uma limpeza devolve espaço em disco quando os ficheiros eram caches reais, registos antigos ou instaladores que pode transferir outra vez. Devolve velocidade apenas no caso acima, em que o disco de arranque estava demasiado cheio para trabalhar. Um Mac com um disco meio vazio e um gráfico de Memória vermelho não fica mais rápido porque um limpador apagou `~/Library/Caches`. Fica com um próximo arranque mais lento das apps cujas caches removeu.

Encontre que linha da tabela corresponde ao Mac à sua frente. Mude essa única coisa. Repita a mesma tarefa. Se nada mudou, essa linha era a causa errada.

## Fontes

- Apple, [Se o seu Mac estiver lento](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [Ver a utilização de memória no Monitor de Atividade](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). Swap, ficheiros em cache e o gráfico de Pressão de Memória.
- Apple, [Verificar se o seu Mac precisa de mais RAM](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Verde, amarelo e vermelho, e a nota de que memória livre, por si só, não significa um Mac mais rápido.
- Apple, [Libertar espaço de armazenamento em Mac](https://support.apple.com/en-us/102624). Atualizado a 16 de outubro de 2026.
- Apple, [Itens de Início & Extensões](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Abrir itens automaticamente ao iniciar sessão](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). A omissão com a tecla Shift.
- Apple, [Acerca da indexação do Spotlight](https://support.apple.com/en-us/102321). Atualizado a 25 de agosto de 2026.
- Howard Oakley, [In the background: Spotlight indexing](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10 de fevereiro de 2026.
- Docker Docs, [Alterar as definições do Docker Desktop](https://docs.docker.com/desktop/settings-and-maintenance/settings/). O limite de memória coloca-se, por predefinição, em metade da memória do anfitrião.
- Docker Docs, [Modo Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Docker Docs, [Perguntas Frequentes do Docker Desktop para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). A imagem de disco e o que baixar o seu tamanho máximo apaga.
