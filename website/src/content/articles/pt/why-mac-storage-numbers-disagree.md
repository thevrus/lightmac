---
title: Porque o armazenamento do Mac continua cheio depois de apagar ficheiros
description: O Lixo, o espaço purgável e uma imagem de disco esparsa mudam cada um o significado de «livre». Eis que número de armazenamento do Mac pode realmente libertar hoje.
date: 2026-12-10
updated: 2026-12-11
---

O armazenamento pode chamar «usado» a três coisas diferentes. Só uma delas é espaço que pode libertar hoje. O Lixo guarda ainda os seus ficheiros. O espaço purgável é contado como disponível e como usado. Uma imagem de disco esparsa pode parecer tão grande como o seu limite usando muito menos. Leia-os separadamente.

## Porque apagar ficheiros não libertou espaço?

Mover um ficheiro para o Lixo não liberta o disco. [A Apple diz que o espaço volta quando esvaziar o Lixo.](https://support.apple.com/en-us/102624) Até lá, o Armazenamento tem razão em continuar a contar esses ficheiros, e uma limpeza que parou no Lixo não terminou o trabalho que o número no ecrã implica.

Olhe para o Lixo antes de o esvaziar. O ponto dessa espera é poder repor um ficheiro. O LightMac coloca lá o que remove, por isso «libertado» na app é espaço que volta quando o Lixo é esvaziado, não quando a limpeza termina. Ao fim de 7 dias, o LightMac apaga o que a limpeza moveu, salvo se desativar isso nas Definições.

## Porque diz um instalador que o disco está cheio quando o Finder mostra espaço?

[A Apple separa duas palavras que as pessoas tratam como uma.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) Espaço livre é fisicamente aberto. Espaço disponível é espaço livre mais caches purgáveis. Os mesmos bytes podem estar disponíveis e usados ao mesmo tempo.

É por isso que o Finder pode parecer espaçoso enquanto um instalador diz que o disco está cheio. O instalador pediu espaço fisicamente livre. O Armazenamento respondeu com espaço disponível, purgável incluído. Nenhum dos números é uma falha. São respostas a perguntas diferentes.

Não limpa «purgável» como uma pasta. O macOS elimina-o quando uma descarga, uma cópia ou uma instalação precisa do espaço. Persegui-lo com um limpador, como se fosse uma pilha de lixo com um caminho, é como as pessoas acabam por apagar algo que nunca foi uma cache. O que não tocar enquanto liberta espaço real está em [O que um limpador de Mac nunca deve apagar](/pt/articles/what-a-mac-cleaner-must-never-delete/).

## Como apago snapshots locais do Time Machine?

O Time Machine guarda snapshots locais no Mac para poder restaurar um ficheiro quando o disco de cópia está desligado. [A página da Apple](https://support.apple.com/en-us/102154), atualizada a 6 de julho de 2026, diz que o disco de arranque recebe um snapshot cerca de uma vez por hora, guardado durante 24 horas, mais um snapshot da última cópia bem-sucedida até o espaço ser necessário, mais um feito antes de uma atualização do macOS.

A mesma página diz que o seu Mac conta o espaço dos snapshots como armazenamento disponível. Não se supõe que os snapshots bloqueiem uma descarga, uma cópia ou uma instalação. O Time Machine apaga-os à medida que envelhecem, e quando algo mais precisa do espaço. Num disco com muito espaço livre, podem ficar.

Se os quiser eliminados agora, os próprios passos da Apple não usam o Terminal. Abra as definições do Time Machine (Definições do Sistema, Geral, Time Machine no macOS Ventura e posterior). Clique em Opções, escolha Manualmente em Frequência de Cópia, e clique em OK. Espere alguns minutos. Volte a ativar o agendamento. O Time Machine continua a lembrar os discos de cópia.

Pode olhar primeiro. No Utilitário de Disco, escolha Ver, depois Mostrar Snapshots APFS, e selecione o volume de arranque. A tabela tem uma coluna Tipo. Um snapshot do Time Machine e um snapshot do sistema não são a mesma linha. Este artigo não dará um comando que apague cada snapshot no disco. Listá-los basta para ver se algum existe:

```
tmutil listlocalsnapshots /
```

Esse comando só lê.

## Porque é o Docker.raw tão grande?

O Docker Desktop guarda contentores e imagens Linux numa imagem de disco no Mac. [As Perguntas Frequentes do Docker para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) dizem que outras ferramentas podem mostrar o tamanho máximo desse ficheiro, não o espaço que está a usar. Definições, Recursos, Avançado mostra ambos os valores: o teto, e o que a imagem realmente consome.

O Finder é muitas vezes a ferramenta a mostrar o teto. Um ficheiro que parece enorme lá pode estar a usar uma fração disso. Apagá-lo no Finder deita fora a máquina Linux: imagens, contentores e volumes. Baixar o tamanho máximo faz o mesmo. O Docker diz que a imagem atual é apagada, e tudo nela vai com ela.

Para ver o que é realmente recuperável, peça ao Docker, a partir de uma janela normal do Terminal:

```
docker system df
```

`docker system prune` remove contentores parados, redes não utilizadas, imagens pendentes e cache de compilação. Pede primeiro. Não remove volumes salvo se adicionar uma opção que este artigo não adicionará, porque os volumes contêm bases de dados e outros dados que quis guardar. Sair do Docker quando terminar de o usar é a questão de velocidade, tratada em [Porque é que o meu Mac está lento?](/pt/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Em que número agir

| O que está a olhar | O que inclui | O que pode fazer hoje |
| --- | --- | --- |
| Armazenamento, após uma limpeza que usou o Lixo | Ficheiros ainda no Lixo | Abrir o Lixo, verificar, esvaziá-lo |
| Espaço disponível, maior do que o espaço livre | Espaço livre mais caches purgáveis e snapshots locais | Deixar o macOS libertar esse espaço quando algo precisar dele |
| Um ficheiro enorme no Finder, uma imagem de disco Docker | O tamanho máximo da imagem, que pode estar muito acima dos bytes usados | Ler o tamanho real nas definições do Docker. Fazer prune dentro do Docker |

Se o disco de arranque estiver genuinamente cheio, e o Mac estiver lento por causa disso, esse é um problema diferente de um número que apenas parece cheio. As verificações para um Mac lento estão no artigo ligado acima.

## Fontes

- Apple, [Libertar espaço de armazenamento em Mac](https://support.apple.com/en-us/102624). Atualizado a 16 de outubro de 2026. O Lixo guarda os bytes até o esvaziar.
- Apple, [Encontrar e apagar ficheiros no seu Mac](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Espaço livre e espaço disponível.
- Apple, [Acerca de snapshots locais do Time Machine](https://support.apple.com/en-us/102154). Atualizado a 6 de julho de 2026. Quanto tempo os snapshots duram, e como a Apple diz para os apagar.
- Apple, [Ver snapshots APFS no Utilitário de Disco](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Docker Docs, [Perguntas Frequentes do Docker Desktop para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Tamanho máximo versus espaço consumido, e o que baixar o limite apaga.
