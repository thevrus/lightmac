---
title: "Onde o Ollama guarda modelos num Mac, e posso apagá-los?"
description: O Ollama guarda modelos em ~/.ollama/models. Remova um com ollama rm e faça pull dele outra vez mais tarde. Não apague ficheiros à mão, e OLLAMA_MODELS move a pasta.
date: 2026-12-18
path: ~/.ollama/models
safe: Sim, quando aceitar transferir outra vez. Use ollama rm, não o Finder, para que os registos do próprio Ollama fiquem corretos.
comesBack: Sim, com ollama pull. A espera é a descarga, e os modelos são grandes.
lightmac: Só revisão. Os modelos nunca estão na Limpeza com um clique. A limpeza da app leva os registos Ollama e as suas caches da app.
measured: 46 GB em ~/.ollama/models num dos nossos Macs, três modelos de 7.7 GB, 18 GB e 23 GB (dezembro de 2026)
---

O Ollama guarda modelos em `~/.ollama/models` num Mac. Pode remover qualquer um deles, porque `ollama pull` transfere um outra vez. Use `ollama rm` para isso, para que a lista do próprio Ollama se mantenha sincronizada com o disco.

## Onde o Ollama guarda os seus modelos?

As Perguntas Frequentes do Ollama dão `~/.ollama/models` no macOS. Num dos nossos Macs, essa pasta tinha 46 GB para três modelos, de 7.7 GB, 18 GB e 23 GB, e `ollama list` mostrou todos eles modificados pela última vez dois meses antes. Dentro dela vimos pastas `blobs` e `manifests`. Os blobs são ficheiros nomeados por hash, por isso não consegue dizer pelo Finder que modelo detém que ficheiro.

## Como vejo e removo modelos?

```
ollama list
ollama rm MODEL
```

`ollama list` mostra cada modelo com o seu tamanho e quando foi modificado. O texto de ajuda de `ollama rm` lê «Remover um modelo» e aceita um ou mais nomes de modelos, por isso `ollama rm gemma4` é a forma que a documentação da CLI do Ollama usa.

Para recuperar um:

```
ollama pull MODEL
```

## Posso apagar ficheiros na pasta blobs à mão?

Não. Os nomes dos blobs são hashes, e os seus manifestos apontam para eles. Um ficheiro que remove à mão pode deixar um modelo que ainda aparece em `ollama list` e falha ao correr. `ollama rm` remove um modelo através do Ollama, que sabe o que detém. Não encontrámos a documentação do Ollama sobre como os blobs são partilhados entre modelos, por isso deixamos esse detalhe de fora e dizemos só isto: use o comando.

## Como movo os modelos para outro disco?

Defina `OLLAMA_MODELS` para a pasta que quer. As Perguntas Frequentes do Ollama dizem que, se executar o Ollama como uma app macOS, define variáveis de ambiente com `launchctl`, depois reinicia a app:

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Copie ou faça pull outra vez dos modelos para a nova pasta, porque a nova localização começa vazia. Após uma mudança, o antigo `~/.ollama/models` é a pasta a limpar.

## Vale a pena remover modelos que raramente uso?

Normalmente, sim, se estiver curto de espaço. Três modelos ocuparam 46 GB nesse Mac, e cada um está a uma descarga de tamanho conhecido de distância. Um modelo que abriu na semana passada não é o a remover. Um modelo de há dois meses que não executou desde então é.

| O quê | Onde | Volta |
| --- | --- | --- |
| Modelos | `~/.ollama/models` | `ollama pull MODEL`, uma descarga completa |
| Registos | `~/.ollama/logs` | Escritos outra vez à medida que o Ollama corre |
| Caches da app | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | Reconstruídas pela app |

## O que o LightMac faz com o Ollama

Os modelos estão em revisão. São grandes e não são uma cache, por isso o LightMac mostra-os e espera que escolha. Os registos Ollama em `~/.ollama/logs` são lixo e entram na Limpeza com um clique. A limpeza da app leva as caches da app em `~/Library/Caches/com.electron.ollama` e `~/Library/Caches/ollama`, mesmo usadas recentemente. O comando `clm` espera até estarem sem uso há 3 dias. Tudo o que o LightMac remove vai para o Lixo, e Anular repõe-o. A lista completa está em [O que o LightMac limpa](/pt/safety/).

Outras pastas de modelos locais funcionam da mesma forma: [Modelos LM Studio](/pt/folders/lm-studio-models/) e a [cache Hugging Face](/pt/folders/huggingface-cache/) ambas esperam por si. Se também executa o executor de modelos do Docker, veja [Docker.raw](/pt/folders/docker-raw/). A espera de cada pasta de programador está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Ollama, [Perguntas Frequentes](https://docs.ollama.com/faq). Localização dos modelos no macOS, `OLLAMA_MODELS`, e definir variáveis com `launchctl` para a app para Mac.
- Ollama, [Referência da CLI](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` e `ollama rm --help`, executados localmente. Lista de comandos e a linha de utilização do `rm`.
