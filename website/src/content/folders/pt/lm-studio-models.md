---
title: "Onde o LM Studio guarda modelos, e posso apagá-los?"
description: Sim. O LM Studio guarda modelos em ~/.lmstudio/models, uma pasta por editor e modelo. Transfira-os outra vez com lms get, e mude a pasta em My Models.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Sim, quando aceitar transferir outra vez. Remova um modelo de My Models, ou apague a sua pasta.
comesBack: Sim, com lms get ou com o transferidor dentro da app. A espera é a descarga.
lightmac: Só revisão. Os modelos nunca estão na Limpeza com um clique. A limpeza da app leva os registos do servidor e as caches da app.
measured: Vazia num dos nossos Macs em dezembro de 2026 (8 KB)
---

O LM Studio guarda os modelos transferidos em `~/.lmstudio/models`, e sim, pode apagá-los. Cada um é transferido outra vez a partir da app ou com `lms get`. São grandes, por isso o custo real é a espera, e a pasta vale a pena verificar se está curto de espaço.

## Onde está a pasta de modelos do LM Studio?

O guia de importação do LM Studio mostra o esquema como `~/.lmstudio/models/`, depois uma pasta de editor, uma pasta de modelo, e o ficheiro do modelo dentro. O seu exemplo é `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. Esse esquema segue a forma como os modelos do Hugging Face são nomeados.

A documentação do LM Studio não indica o caminho por predefinição como regra, por isso verifique o separador My Models para a pasta que a sua cópia usa. O separador é também onde a pasta é alterada. No Mac que medimos, `~/.lmstudio/models` tinha 8 KB e estava vazia, por isso não temos valor de tamanho.

O LightMac também procura num segundo local, `~/.cache/lm-studio/models`. Esse caminho é um detalhe do LightMac e não vem da documentação do LM Studio.

## Como listo os modelos em disco?

```
lms ls
```

A documentação da CLI do LM Studio descreve-o como listar os modelos transferidos para a sua máquina, com tamanho, arquitetura e parâmetros. `lms ls --detailed` mostra mais por modelo, `--llm` e `--embedding` filtram por tipo, e `--json` é para scripts.

## Como transfiro um modelo outra vez?

```
lms get <model>
```

A documentação descreve `lms get` como pesquisa e descarga. Acrescente `@` e uma quantização para escolher uma, por exemplo `llama-3.1-8b@q4_k_m`. `--gguf` e `--mlx` limitam as opções a um formato. Sem nome de modelo, mostra recomendações escolhidas pela equipa.

## Como apago um modelo?

Apague-o na app, ou remova a sua pasta no diretório de modelos. Não encontrámos um comando `lms` para remover um modelo na documentação da CLI do LM Studio, cuja lista de modelos locais abrange chat, get, import, load, ls e ps. Por isso não lhe podemos apontar nenhum.

## Como mudo o diretório de modelos?

O guia de descargas do LM Studio diz que muda o diretório de modelos no separador My Models. Mova as pastas de editor existentes para o novo diretório no mesmo esquema, ou transfira outra vez. `lms ls` lê a pasta que definiu lá.

## O que mais escreve o LM Studio?

| O quê | Onde | Volta |
| --- | --- | --- |
| Modelos | `~/.lmstudio/models` | Transferir outra vez |
| Registos do servidor | `~/.lmstudio/server-logs` | Escritos à medida que o servidor corre |
| Caches da app | Em `~/Library/Caches` | Reconstruídas pela app |

As conversas são uma pasta diferente, `~/.lmstudio/conversations`, segundo a documentação de chat do LM Studio. São dados seus e não uma cache.

## O que o LightMac faz com o LM Studio

Os modelos em `~/.lmstudio/models` e `~/.cache/lm-studio/models` estão em revisão. O LightMac mostra-os e espera por si, porque cada um é uma descarga grande. Os registos do servidor em `~/.lmstudio/server-logs` são lixo e entram na Limpeza com um clique, e a limpeza da app leva as caches da app, mesmo usadas recentemente. O comando `clm` espera até estarem sem uso há 3 dias. Tudo o que o LightMac remove vai para o Lixo, e Anular repõe-o. A lista completa está em [O que o LightMac limpa](/pt/safety/).

Um modelo que também transferiu para outro local ocupa espaço duas vezes: veja [Modelos Ollama](/pt/folders/ollama-models/) e a [cache Hugging Face](/pt/folders/huggingface-cache/). A espera de cada pasta de programador está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- LM Studio, [Importar modelos](https://lmstudio.ai/docs/app/advanced/import-model). O esquema `~/.lmstudio/models/`.
- LM Studio, [Transferir um LLM](https://lmstudio.ai/docs/app/basics/download-model). Alterar o diretório de modelos em My Models.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) e [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Opções e utilização.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). A lista de comandos `lms`.
- LM Studio, [Chat](https://lmstudio.ai/docs/app/basics/chat). A pasta de conversas.
