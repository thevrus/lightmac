---
title: "Posso apagar o DeviceSupport iOS do Xcode? O que contém e o que volta"
description: Sim. As pastas DeviceSupport são cópias de símbolos de dispositivos que ligou. O Xcode copia-os outra vez, devagar, da próxima vez que essa versão do SO se ligar.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Sim. Contém ficheiros de símbolos de dispositivos que ligou, não os seus projetos nem os seus arquivos.
comesBack: Sim, copiado outra vez a partir do dispositivo da próxima vez que um com essa versão do SO se ligar. A primeira ligação depois é mais lenta.
lightmac: A Limpeza com um clique mantém a versão mais recente do SO por plataforma e leva as mais antigas após 60 dias sem uso.
---

Sim, pode apagar `~/Library/Developer/Xcode/iOS DeviceSupport`. É uma cache de símbolos de depuração dos sistemas operativos de dispositivos que ligou ao Xcode. Nada seu está nela. Se voltar a ligar um dispositivo com essa versão do SO, os símbolos são copiados outra vez, e essa primeira ligação é lenta.

A Apple não documenta esta pasta, por isso esta página diz apenas para que a pasta serve e o que o LightMac observou. Não promete interiores.

## O que está em iOS DeviceSupport?

Uma pasta por versão do SO de um dispositivo que ligou, mais irmãs para as outras plataformas. Cada uma contém símbolos para esse SO, que o Xcode usa quando depura uma app no dispositivo. As suas chamadas à app usam código do sistema que não está no seu projeto, e esses símbolos descrevem-no.

| Pasta | Plataforma |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone e iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | Outros Macs onde depura |

Não verá todas as quatro em todos os Macs. Uma pasta existe só para uma plataforma da qual ligou um dispositivo. Num dos nossos Macs, nenhuma delas existia, porque nenhum dispositivo físico tinha sido ligado.

## É seguro apagar DeviceSupport?

Sim. Estes ficheiros são cópias, e o dispositivo é o original. Se uma versão do SO é antiga e não tem nenhum dispositivo que a execute, pode nunca mais precisar da pasta. Se precisar, o Xcode obtém-na outra vez. O custo habitual é uma espera enquanto o Xcode prepara o dispositivo para depuração.

Saia do Xcode antes de limpar a pasta à mão. Isso evita que o Xcode escreva numa pasta que está a remover.

## Quanto espaço posso recuperar?

Contém uma pasta para cada versão do SO que ligou, por isso um telemóvel atualizado através de vários lançamentos pode deixar várias. Verifique quão grande é o seu antes de decidir:

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

Esse comando só lê. As pastas de versões para as quais já não tem nenhum dispositivo são as que vale a pena remover. A versão mais recente é a de que mais provavelmente precisará na sua próxima ligação.

## O que o LightMac faz com DeviceSupport

O LightMac mantém a versão mais recente do SO em cada pasta de plataforma e deixa-a em paz. As versões mais antigas entram na Limpeza com um clique quando estiverem sem uso há 60 dias. As suas caches de símbolos entram após 3 dias. Tudo o que é removido vai para o Lixo, e Anular repõe-o.

Essa regra mantém a pasta que provavelmente usará e limpa as que já ultrapassou. A lista do que Limpar pode levar está em [O que o LightMac limpa](/pt/safety/).

## DeviceSupport é o mesmo que simuladores ou arquivos?

Não. DeviceSupport é para dispositivos físicos. [Simuladores](/pt/folders/xcode-simulators/) são uma pasta separada, e um dispositivo simulador contém apps e dados que não voltam. [Arquivos](/pt/folders/xcode-archives/) são compilações que enviou, e a Apple diz-lhe para os guardar. Das três, DeviceSupport é a que volta por si própria.

Quanto tempo cada pasta de programador demora a voltar está em [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Apple, [Compilar a sua app para incluir informação de depuração](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). O que são símbolos de depuração e porque depurar precisa deles.
- Apple, [Gerir os seus dispositivos simulados e físicos no Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Emparelhar dispositivos físicos com o Xcode.
- A Apple não publica nenhuma página para as próprias pastas DeviceSupport. Os nomes de pastas e as irmãs por plataforma vêm de verificar os nossos próprios Macs e as regras do LightMac.
