---
title: "Posso apagar o DerivedData do Xcode? O que contém e o que custa"
description: Sim. ~/Library/Developer/Xcode/DerivedData é saída de compilação. Apagá-lo custa uma compilação completa e um novo índice por projeto, e nada seu está nele.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Sim. Contém saída de compilação, índices e registos. O seu código fonte, histórico git e arquivos não estão nele.
comesBack: Tudo exceto registos antigos de compilação e testes. A próxima compilação de cada projeto é uma compilação completa, e a indexação recomeça.
lightmac: A limpeza da app leva DerivedData, também pastas recentes com o Xcode fechado. A pasta de um projeto apagado sai de imediato.
measured: 1.6 MB na pasta por predefinição, e 1.4 GB do mesmo tipo de saída dentro de um pacote Swift (dezembro de 2026)
---

Sim, pode apagar o DerivedData do Xcode. `~/Library/Developer/Xcode/DerivedData` é onde o Xcode coloca o que compila: produtos compilados, o índice de código, registos de compilação e checkouts de pacotes Swift. Nada disso é código fonte. Apague-o e a próxima compilação de cada projeto começa do zero. Esse é todo o custo.

## O que está dentro de DerivedData?

Uma pasta por projeto, nomeada pelo projeto mais um hash, como `MyApp-abcdefghijklmnop`. Dentro de cada uma:

| Pasta | O que contém |
| --- | --- |
| `Build` | Apps compiladas, frameworks e ficheiros de objeto intermédios |
| `Index.noindex` | O índice por trás da completação de código, ir para definição e pesquisa |
| `Logs` | Registos de compilação, testes e execução, os do navegador de Relatórios do Xcode |
| `SourcePackages` | Pacotes Swift com checkout e artefactos binários transferidos |

Ao lado das pastas de projeto ficam caches partilhadas, como `ModuleCache.noindex` e `CompilationCache.noindex`. Todos os projetos as usam, e a próxima compilação volta a enchê-las.

## É seguro apagar DerivedData?

Sim. À parte registos antigos de compilação e testes, nada lá se perde: uma compilação escreve tudo outra vez. Saia do Xcode primeiro se o limpar no Finder. Caso contrário, o Xcode pode estar a escrever na pasta que acabou de remover.

O Xcode 27 acrescentou um item de menu Apagar Derived Data, que limpa a pasta para o projeto que tem aberto. No [laboratório Xcode da WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), a equipa Xcode deu dois bons motivos para o usar: está sem espaço em disco, ou uma compilação está emperrada. Também disseram que limpar para corrigir uma falha é geralmente contornar um erro, e que uma falha que continua a voltar merece um relatório de erro.

## Como apago DerivedData?

Três formas, da mais estreita à mais larga:

1. No Xcode 27, use Apagar Derived Data para o projeto aberto.
2. Para ver a pasta, vá a Xcode > Definições > Localizações e clique na seta ao lado do caminho Derived Data.
3. Para limpar tudo, saia do Xcode e execute:

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

Esse comando salta o Lixo. Arrastar a pasta para o Lixo no Finder faz o mesmo trabalho e pode ser anulado.

## Porque está a minha pasta DerivedData quase vazia?

Num dos nossos Macs, a pasta por predefinição tinha 1.6 MB, que eram apenas duas caches partilhadas. A saída de compilação estava noutro local. Um pacote Swift compilado no Terminal colocou 1.4 GB na sua própria pasta `.build/out`, disposta como DerivedData com `Intermediates.noindex`, `Products` e `ModuleCache.noindex`. `swift build --help` nomeia o motivo: o motor de compilação por predefinição é agora o Swift Build, o mesmo motor que o Xcode usa, e escreve na pasta `.build` do pacote. Um script de compilação que passa `xcodebuild -derivedDataPath <folder>` faz o mesmo de propósito.

Limpar `~/Library/Developer/Xcode/DerivedData` não toca em nenhuma dessas pastas. Antes de decidir que a sua cache de compilação é pequena, procure nos seus projetos pastas `.build` e pastas chamadas `DerivedData`.

## Apagar DerivedData torna o Xcode mais rápido?

Por si só, não. A primeira compilação depois é mais lenta, porque nada está em cache. As compilações depois correm à velocidade habitual. O que limpar pode corrigir é um estado avariado: resultados de índice obsoletos, uma compilação que falha até começar limpa, ou pré-visualizações que se recusam a atualizar. Se esse não é o seu problema, o único ganho é espaço em disco.

## O que o LightMac faz com DerivedData

O LightMac lê a que projeto cada pasta DerivedData pertence. Quando o projeto desapareceu do disco, nada voltará a reconstruir essa pasta, por isso entra na limpeza com um clique de imediato. Quando o projeto ainda existe, a limpeza da app deixa em paz uma pasta usada recentemente enquanto o Xcode está aberto. Com o Xcode fechado pode levar a pasta de um projeto recente, e a compilação seguinte será completa. O comando `clm` espera até a pasta estar sem uso há 3 dias. Tudo o que o LightMac remove vai para o Lixo, e Anular repõe-o. A lista completa do que pode limpar está em [O que o LightMac limpa](/pt/safety/).

As outras grandes pastas Xcode funcionam de forma diferente. [Simuladores](/pt/folders/xcode-simulators/) contêm apps e dados que lá colocou. [Suporte de dispositivos](/pt/folders/xcode-device-support/) só volta quando volta a ligar esse dispositivo, e [arquivos](/pt/folders/xcode-archives/) nunca voltam. Quanto tempo espera depois de apagar cada pasta de programador está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Apple, [Laboratório de Grupo Xcode Tips and Tricks](https://developer.apple.com/videos/play/wwdc2026/8013/), sessão 8013 da WWDC26. O menu Apagar Derived Data, e quando a equipa Xcode acha que deve usá-lo.
- Apple, página de manual `xcodebuild(1)` (`man xcodebuild` no Terminal). `-derivedDataPath` define a pasta dos dados derivados.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), o motor de compilação por trás do Xcode e, por predefinição, do `swift build`. Confirmado com `swift build --help` no Swift 6.4.
