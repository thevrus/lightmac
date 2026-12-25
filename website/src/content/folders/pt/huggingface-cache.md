---
title: "Posso apagar a cache Hugging Face? Onde vivem modelos e tokens"
description: Sim. ~/.cache/huggingface/hub contém modelos e conjuntos de dados que podem ser transferidos outra vez. Use hf cache rm para os remover, e deixe o ficheiro do token na pasta acima em paz.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Sim para hub, datasets e xet, que são transferidos outra vez na próxima utilização. Não para o ficheiro do token ao lado deles.
comesBack: Sim. Da próxima vez que uma biblioteca pedir um modelo ou conjunto de dados, transfere-o outra vez.
lightmac: Só revisão. hub, datasets e xet são listados, nunca na Limpeza com um clique, e o ficheiro do token nunca está na lista.
measured: Vazia num dos nossos Macs em dezembro de 2026 (0 bytes)
---

Sim, pode apagar o que está na cache Hugging Face. `~/.cache/huggingface/hub` contém modelos e conjuntos de dados que são transferidos outra vez da próxima vez que algo os pedir. O único ficheiro a manter é o token, que fica na pasta acima dela.

## Onde o Hugging Face guarda modelos num Mac?

Por predefinição em `~/.cache/huggingface/hub`. A documentação do Hugging Face chama à pasta acima `HF_HOME`, e diz que ela guarda o seu token e a cache. Se `XDG_CACHE_HOME` estiver definido e `HF_HOME` não, a pasta pessoal passa a ser `$XDG_CACHE_HOME/huggingface`.

| Pasta ou ficheiro | Variável | O que contém |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | A mãe de tudo o que está abaixo |
| `hub` | `HF_HUB_CACHE` | Modelos, conjuntos de dados e spaces do Hub |
| `datasets` | `HF_DATASETS_CACHE` | Conjuntos de dados carregados pela biblioteca `datasets` |
| `xet` | `HF_XET_CACHE` | Fragmentos de carregamento e dados de preparação da camada de armazenamento Xet |
| `assets` | `HF_ASSETS_CACHE` | Ficheiros que outras bibliotecas guardam em cache, como dados pré-processados |
| `token` | `HF_TOKEN_PATH` | O seu token de acesso |

A cache no Mac que medimos estava vazia, por isso não há valor de tamanho para ela. Os modelos têm rotineiramente vários GB cada, é por isso que esta pasta vale uma olhadela num Mac que executou `transformers` ou `diffusers`.

## Como vejo o que está na cache?

```
hf cache ls
```

Por predefinição agrupa por repositório e imprime o tamanho, a hora do último acesso e a hora da última modificação. Acrescente `--revisions` para listar cada snapshot. Os filtros aceitam tamanhos e idades, como `--filter "size>1GB"` e `--filter "accessed>30d"`. `--sort size:desc` coloca os maiores primeiro.

## Como apago parte dela em segurança?

Use `hf cache rm`. Aceita um repositório como `model/bert-base-cased` ou um hash de revisão, pede antes de apagar, e tem uma pré-visualização:

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

Apaga de forma permanente, por isso não há passo de Lixo. Para limpar tudo o que não foi usado durante um ano, a documentação combina-o com `ls`:

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

Para remover um ficheiro, como uma única quantização GGUF, passe um URI de ficheiro `hf://`. O Hugging Face diz que o ficheiro é transferido outra vez quando for necessário a seguir.

`hf cache prune` remove revisões para as quais nenhuma branch ou tag aponta, ficheiros `.incomplete` residuais de descargas interrompidas, e blobs partilhados que nenhum repositório em cache usa. Também aceita `--dry-run`.

## Porque está a pasta de cache cheia de ligações simbólicas?

Dentro de cada pasta de repositório, `snapshots` contém ligações simbólicas que apontam para ficheiros em `blobs`. Um ficheiro que é o mesmo em duas revisões é guardado uma vez. É por isso que apagar uma pasta de snapshot à mão pode deixar os blobs para trás, e porque `hf cache rm` é a melhor via. Apaga blobs só quando nenhuma outra revisão em cache os usa. O Hugging Face também escreve um ficheiro `CACHEDIR.TAG` para que as ferramentas de cópia saibam que a pasta pode ser transferida outra vez.

## Posso apagar a pasta xet?

Sim. O guia do Hugging Face diz que, para reclamar o espaço que o Xet usa, ou para depurar um problema de cache, pode remover o diretório `xet` por completo. Contém fragmentos e dados de preparação para carregamentos, e os ficheiros transferidos ficam em `hub`. Se um carregamento foi interrompido, poderá ter de recomeçar.

## Posso apagar o ficheiro do token?

Pode, mas depois fica sem sessão iniciada e os modelos gated ou privados não serão transferidos até iniciar sessão outra vez. O LightMac nunca o lista. O ficheiro é `~/.cache/huggingface/token`, ou para onde `HF_TOKEN_PATH` apontar. Se `HF_TOKEN` estiver definido no seu ambiente, esse valor tem precedência sobre o ficheiro.

## O que o LightMac faz com a cache Hugging Face

`~/.cache/huggingface/hub`, `datasets` e `xet` estão em revisão. São mostrados com os seus tamanhos e esperam que os escolha, uma vez que um modelo grande é uma descarga lenta. Não fazem parte da Limpeza com um clique. O ficheiro do token nunca está na lista. Tudo o que o LightMac remove vai para o Lixo, e Anular repõe-o. A lista completa está em [O que o LightMac limpa](/pt/safety/).

Se executa modelos localmente, provavelmente tem mais do que uma loja: [Ollama](/pt/folders/ollama-models/) e [LM Studio](/pt/folders/lm-studio-models/) guardam cada um a sua própria cópia de um modelo que também transferiu aqui. A espera de cada um está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Hugging Face, [Compreender a cache](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Localização por predefinição, esquema de pastas, `hf cache ls`, `rm`, `prune`, o diretório `xet`, `CACHEDIR.TAG`.
- Hugging Face, [Variáveis de ambiente](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
