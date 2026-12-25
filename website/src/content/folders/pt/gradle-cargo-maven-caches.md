---
title: "Posso apagar ~/.gradle, ~/.cargo e ~/.m2? O que cada um contém"
description: Na sua maioria, sim. As caches de descarga Gradle, Cargo e Maven reconstróem na próxima compilação, mas ~/.cargo/bin contém ferramentas que instalou. Eis o que cada pasta é.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: As caches dentro delas, sim. Não ~/.cargo/bin, nem ficheiros de configuração como ~/.m2/settings.xml ou scripts init do Gradle.
comesBack: As dependências são transferidas outra vez na próxima compilação, por isso a primeira compilação depois é lenta e precisa da rede.
lightmac: A limpeza da app leva as caches Gradle, Maven e Cargo, mesmo usadas recentemente. Um CARGO_TARGET_DIR partilhado é sempre decisão sua.
---

Na sua maioria, sim. `~/.gradle`, `~/.cargo` e `~/.m2` contêm cada um uma cache de descarga que a ferramenta de compilação volta a encher na próxima compilação. Cada um também contém algo que não é uma cache: a pasta `bin` do Cargo tem programas que instalou, e o `settings.xml` do Maven e os scripts init do Gradle são configuração. Apague as pastas de cache, não o diretório inteiro.

## O que está em ~/.gradle?

Esta é a pasta pessoal do Gradle, e a [documentação do Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) diz que `GRADLE_USER_HOME` a pode mover. Contém:

| Pasta | O que é |
| --- | --- |
| `caches` | Dependências transferidas e outras caches |
| `wrapper/dists` | Versões do Gradle transferidas pelos wrappers de projeto |
| `jdks` | JDKs transferidos para toolchains |
| `daemon` | Registo do daemon e registos |
| `init.d` | Os seus scripts init globais. Guarde-os. |
| `gradle.properties` | As suas definições globais, muitas vezes com credenciais. Guarde-as. |

O Gradle já limpa. Segundo a sua documentação, versões de wrapper lançadas não utilizadas são mantidas durante 30 dias e versões snapshot durante 7, e a cache de dependências elimina artefactos não utilizados há mais de 30 dias. A limpeza corre em segundo plano quando o daemon para, no máximo uma vez a cada 24 horas. Altera a retenção num script init em `init.d`, por exemplo `cache-settings.init.gradle.kts`, com definições como `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, e `cleanup = Cleanup.DISABLED` desativa-a. O Gradle diz que a limpeza de cache só pode ser configurada através de scripts init. Após uma limpeza manual, uma compilação executada com `--offline` falha se um módulo não estiver em cache.

## O que está em ~/.cargo?

A [pasta pessoal](https://doc.rust-lang.org/cargo/guide/cargo-home.html) do Cargo contém:

| Pasta | O que é |
| --- | --- |
| `bin` | Programas instalados com `cargo install` ou `rustup`. Não é uma cache. |
| `config.toml`, `credentials.toml` | As suas definições Cargo e tokens de registo. Guarde-os. |
| `registry/index` | Metadados dos crates num registo |
| `registry/cache` | Arquivos `.crate` transferidos |
| `registry/src` | Esses arquivos, descomprimidos |
| `git/db`, `git/checkouts` | Dependências git |

O livro do Cargo diz que pode em teoria remover qualquer parte da cache, e o Cargo restaurará as fontes descomprimindo um arquivo, fazendo checkout de um repositório ou transferindo outra vez. O Cargo também limpa por si próprio. Acompanha o uso da cache global e apaga ficheiros transferidos não usados durante 3 meses e ficheiros que pode regenerar sem rede após 1 mês. Essa verificação corre no máximo uma vez por dia por predefinição, e `cache.auto-clean-frequency` (ou `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) muda-a. Não corre offline. A saída de compilação numa pasta `target` de um projeto não é acompanhada: `cargo clean` remove-a, e `cargo clean -n` mostra o que isso apagaria.

## O que está em ~/.m2?

O repositório local do Maven é `~/.m2/repository` por predefinição, como [`localRepository`](https://maven.apache.org/settings.html) documenta. O Maven diz que guarda em cache descargas remotas e contém artefactos que compilou localmente e não lançou. O seu guia diz que não precisa de o gerir, «exceto limpá-lo se estiver curto de espaço em disco». O senão é a segunda parte. Um artefacto que compilou com `mvn install` e nunca publicou existe só lá, por isso olhe antes de apagar a pasta. Ao lado, `~/.m2/settings.xml` e `settings-security.xml` contêm as suas definições e palavras-passe encriptadas; não fazem parte do repositório e devem ficar.

Para uma limpeza mais estreita, o objetivo [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) do plugin de dependências remove as dependências do projeto atual do repositório local:

```
mvn dependency:purge-local-repository -DreResolve=false
```

Por predefinição volta a resolvê-las depois de apagar, e `-DreResolve=false` desativa isso. Fora de um projeto, `-DmanualInclude=group:artifact` nomeia o que remover.

## Como verifico tamanhos primeiro?

Estes só leem:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Depois `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` mostra as partes que podem sair. Nenhuma destas pastas existia no Mac que medimos, por isso não temos tamanho para citar.

## O que o LightMac faz com estas caches

A limpeza da app leva `~/.gradle/caches`, `native`, `wrapper/dists` e `jdks`, `~/.m2/repository` do Maven e `wrapper/dists`, e `registry` (cache, src, index) e `git` do Cargo, mesmo usados recentemente. O comando `clm` espera até estarem sem uso há 3 dias. A exceção é um `~/.m2/repository` com as suas próprias compilações locais (ver abaixo). Os registos do daemon Gradle com mais de 7 dias contam como lixo. Um `CARGO_TARGET_DIR` partilhado entre projetos é sempre decisão sua. Nunca toca em `~/.cargo/bin`. Tudo o que é removido vai para o Lixo, e Anular repõe-o. Veja [O que o LightMac limpa](/pt/safety/).

As compilações locais não lançadas do Maven são a única coisa nestas pastas que uma descarga não pode substituir. Se `~/.m2/repository` tiver algo lá colocado por `mvn install` ou `publishToMavenLocal`, o LightMac põe a pasta inteira em revisão e nunca a assinala. Se tiver apenas descargas, é tratada como as outras caches. Relacionado: [caches npm, pnpm e Yarn](/pt/folders/npm-pnpm-yarn-caches/) e [a cache do Homebrew](/pt/folders/homebrew-cache/). A espera de cada uma está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Gradle, [Diretório pessoal do utilizador Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) e [Cache de dependências](https://docs.gradle.org/current/userguide/dependency_caching.html). Esquema, valores de retenção por predefinição, definições de scripts init, `--offline`.
- Cargo, [Pasta pessoal do Cargo](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Configuração: cache](https://doc.rust-lang.org/cargo/reference/config.html) e [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Pastas, idades e frequência de limpeza automática.
- Maven, [Introdução a repositórios](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Definições](https://maven.apache.org/settings.html) e [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
