---
title: "Posso apagar o Docker.raw? Porque parece enorme e não encolhe"
description: Não. O Docker.raw é toda a imagem de disco do Docker Desktop, por isso apagá-lo perde cada imagem, contentor e volume. O Finder mostra o seu tamanho máximo, não o que usa.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: Não. Contém cada imagem, contentor e volume no Docker Desktop. Faça prune de dentro do Docker.
comesBack: Imagens e cache de compilação voltam com um pull ou uma compilação. Volumes e qualquer coisa que criou dentro de contentores não.
lightmac: Só revisão, e não faz parte de Limpar. O LightMac nunca apaga o Docker.raw nem volumes. Pode executar dois comandos de prune restritos por si.
---

Não, não apague o Docker.raw. Num Mac, o Docker Desktop guarda os seus contentores e imagens Linux num grande ficheiro de imagem de disco, e esse ficheiro é todo o armazenamento do Docker. Apague-o e cada imagem, contentor e volume vai com ele. Se quer o espaço, faça prune de dentro do Docker e leia primeiro o tamanho real do ficheiro.

## Onde está o Docker.raw num Mac?

As Perguntas Frequentes do Docker para Mac dão `~/Library/Containers/com.docker.docker/Data/vms/0/data` como a pasta, com `Docker.raw` nela. A localização atual é mostrada em Definições em Recursos de MF, e pode alterá-la lá com Localização da imagem de disco e Aplicar. O Docker avisa contra mover o ficheiro no Finder, porque o Docker Desktop pode perder-lhe a pista.

O caminho pode diferir no seu Mac se a localização da imagem de disco tiver sido alterada, por isso verifique Definições antes de procurar no Finder. O Mac que medimos não tem Docker instalado, por isso esta página não tem medição própria de tamanho.

## Porque mostra o Finder um Docker.raw enorme?

O Finder, e muitas outras ferramentas, comunicam o tamanho máximo do ficheiro, não o espaço que usa. A imagem de disco cresce à medida que a usa. O exemplo do próprio Docker é um ficheiro que usa cerca de 2.3 GB em disco face a um máximo de 64 GB. Um Docker.raw que o Finder chama de 64 GB pode estar a ocupar uma pequena fração disso.

Para ver o valor real, execute isto na pasta de dados:

```
ls -klsh Docker.raw
```

O primeiro número são os blocos realmente usados. Para o que está dentro da imagem, use `docker system df -v`.

## Porque não encolhe o ficheiro depois de fazer prune?

Fazer prune liberta espaço dentro do disco Linux, e o Docker tem depois de devolver esse espaço ao Mac. As Perguntas Frequentes do Docker dizem que apagar imagens liberta espaço, mas o espaço não é libertado automaticamente quando ficheiros são apagados dentro de contentores a correr, e que o anfitrião pode demorar alguns minutos a mostrar a mudança.

Para pedir ao Docker que devolva espaço, as Perguntas Frequentes dão este comando:

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Verifique o resultado com `ls -klsh Docker.raw` e não com o valor de tamanho máximo do Finder.

## O que remove o docker system prune?

Por predefinição remove contentores parados, redes não usadas por um contentor, imagens pendentes e cache de compilação não utilizada. Pede confirmação primeiro. Os volumes são mantidos salvo se adicionar uma opção.

| Comando | O que remove |
| --- | --- |
| `docker system df` | Nada. Mostra o espaço usado por imagens, contentores, volumes e cache de compilação |
| `docker image prune` | Só imagens pendentes. `-a` acrescenta cada imagem que nenhum contentor usa |
| `docker builder prune` | Cache de compilação. `--filter until=168h` limita-a a cache com mais de uma semana |
| `docker system prune` | Contentores parados, redes não utilizadas, imagens pendentes, cache de compilação |
| `docker system prune --volumes` | O acima, mais volumes anónimos que nenhum contentor usa |

Os volumes são onde vivem bases de dados e outros dados, por isso deixe-os de fora salvo se souber o que cada um contém. Liste-os primeiro com `docker volume ls`. O Docker mantém-nos fora do prune por predefinição para que dados importantes não sejam apagados por acidente.

## Como torno o Docker.raw mais pequeno para sempre?

Baixar o tamanho da imagem de disco em Definições em Recursos de MF define um novo máximo. As Perguntas Frequentes do Docker são claras quanto ao custo: reduzir o máximo apaga a imagem de disco atual, e todos os contentores e imagens perdem-se. Faça cópia de qualquer coisa de que precise primeiro, e exporte quaisquer dados de volume de que se importe.

Por isso a ordem é: execute `docker system df`, faça prune do recuperável, execute o comando de reclamação, depois verifique o tamanho real. Redimensione só se aceitar começar o Docker do zero.

## O que o LightMac faz com o Docker

O Docker está em revisão, e nada dele está na Limpeza com um clique. O ecrã Programador > Docker do LightMac mostra o que o próprio prune do Docker libertaria, lido de `docker system df`. Um botão executa exatamente `docker builder prune -f --filter until=168h` e `docker image prune -f`, e nada mais. Pede primeiro, porque esse prune é do próprio Docker e permanente: sem Lixo, sem Anular. Nunca apaga o Docker.raw nem volumes.

As imagens de disco de OrbStack, Colima, Lima, Tart, minikube e Podman estão protegidas e nunca são removidas. A limpeza da app leva a cache local Buildx em `~/.docker/buildx/cache`, mesmo usada recentemente. O comando `clm` espera até estar sem uso há 3 dias. Os modelos do Docker Model Runner em `~/.docker/models` esperam em revisão, uma vez que `docker model pull` os obtém outra vez. Os ficheiros que o LightMac remove por si próprio vão para o Lixo, e Anular repõe-nos. A lista completa está em [O que o LightMac limpa](/pt/safety/).

Os dados do Docker são apenas uma das grandes lojas. [Modelos Ollama](/pt/folders/ollama-models/) e [descargas Hugging Face](/pt/folders/huggingface-cache/) também só voltam ao transferir outra vez, e [a cache do Homebrew](/pt/folders/homebrew-cache/) é a barata. A espera de cada um está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Docker, [Perguntas Frequentes do Docker Desktop para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Caminho da imagem de disco, tamanho máximo versus real, comando de reclamação, redimensionamento.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). O que remove, e `--volumes`.
- Docker, [Fazer prune de objetos Docker não utilizados](https://docs.docker.com/engine/manage-resources/pruning/). Prune de imagens, contentores, volumes e cache de compilação, e filtros `until`.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` para detalhe.
- Docker, [Definições do Docker Desktop](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Localização da imagem de disco e limite de utilização de disco.
