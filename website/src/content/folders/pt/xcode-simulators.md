---
title: "Posso apagar simuladores Xcode? Dispositivos vs runtimes, em segurança"
description: Sim, mas duas coisas diferentes se escondem sob um nome. Dispositivos contêm as suas apps de teste e dados. Runtimes são as grandes imagens do SO, e o Xcode pode transferi-las outra vez.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: Na sua maioria. Um runtime é uma descarga que pode obter outra vez. Um dispositivo contém apps e dados que lá colocou, e esses não voltam.
comesBack: Um runtime volta a ser transferido pelo Xcode. Um dispositivo apagado pode ser refeito, vazio. As suas apps e dados desapareceram.
lightmac: A Limpeza com um clique só leva um simulador cujo runtime foi removido, uma vez que já não consegue arrancar. Todos os outros simuladores esperam por si.
measured: 23 GB em CoreSimulator/Devices em 6 simuladores em 2 runtimes (iOS 26.5 e iOS 27.0); o maior simulador tem 6.07 GB e o menor 2.35 GB, no Xcode 27.3 (dezembro de 2026)
---

Sim, pode apagar simuladores, mas «simulador» significa duas coisas, e comportam-se de forma diferente. Um runtime é a imagem do sistema operativo, e o Xcode transfere-a outra vez sempre que pedir. Um dispositivo é um telemóvel simulado com as suas próprias apps e dados. Apagar um dispositivo está mais próximo de limpar um telemóvel do que de limpar uma cache.

## Qual é a diferença entre um dispositivo simulador e um runtime?

Um runtime é o próprio sistema iOS (ou watchOS, tvOS, visionOS). Um dispositivo é um modelo, como um iPhone, configurado para correr num runtime.

| | Dispositivo | Runtime |
| --- | --- | --- |
| O que é | Um telemóvel simulado, com as suas apps, definições e ficheiros | A imagem do SO que o dispositivo arranca |
| Onde | `~/Library/Developer/CoreSimulator/Devices`, uma pasta por dispositivo | Gerido pelo Xcode, não dentro dessa pasta |
| Perdido se apagado | As suas apps de teste e os seus dados | Nada no runtime. Dispositivos construídos nele param de arrancar até o reinstalar, e a Limpeza do LightMac leva-os então |
| Remover com | Device Hub, ou `simctl delete` | Xcode > Definições > Componentes, ou `simctl runtime delete` |

Num dos nossos Macs, a pasta Devices tinha 23 GB em 6 simuladores em 2 runtimes. O maior simulador tinha 6.07 GB e o menor 2.35 GB. `xcrun simctl runtime list` mostrou os dois runtimes como imagens de disco separadas, por isso esses 23 GB não os incluíam.

## Como apago runtimes não utilizados?

No Xcode, escolha Xcode > Definições e clique em Componentes. [A documentação da Apple](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) diz que o Xcode mostra cada componente instalado com o armazenamento que pode recuperar. Em Outras Plataformas Instaladas, clique no botão de informação ao lado de um runtime e clique em Apagar. Para recuperar um, use o botão Obter, ou Adicionar Plataformas para um lançamento mais antigo.

A partir do Terminal, liste primeiro. Listar só lê:

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` mostra as opções de apagamento: um runtime específico, `--notUsedSinceDays <days>`, `--unusable`, ou `--outdated`. Também tem `--dry-run`, que imprime o que seria apagado e não apaga nada. Execute isso primeiro.

## O que faz o simctl delete unavailable?

Apaga dispositivos simuladores que o Xcode atual não consegue correr. `xcrun simctl help delete` descreve-o como apagar «dispositivos que não são suportados pelo SDK Xcode atual». Depois de remover um runtime, os dispositivos construídos nele ficam para trás sem forma de arrancar, e este comando limpa-os.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

O primeiro comando mostra quais dispositivos estão marcados como indisponíveis. O mesmo texto de ajuda lista duas outras formas. `unused-default` remove dispositivos por predefinição nunca utilizados, e `all` remove cada dispositivo. Um dispositivo apagado desta forma desapareceu. As suas apps e dados não voltam.

## É seguro apagar um dispositivo simulador?

É seguro para o seu Mac e para o seu código fonte. Nada num dispositivo é código fonte. O que perde é o que configurou nele: uma conta de teste com sessão iniciada, uma base de dados preenchida à mão, um estado de app semeado. Se reconstruir isso a partir de um script, apagar não custa nada. Se não, guarde o dispositivo.

Pode sempre fazer um novo. O Device Hub, que a Apple documenta em [Gerir os seus dispositivos simulados e físicos](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub), cria um simulador para qualquer runtime instalado, ou `xcrun simctl create <name> <device type> [<runtime>]` faz o mesmo. O novo dispositivo começa vazio.

Não arraste a pasta CoreSimulator para o Lixo à mão. O Xcode e o `simctl` mantêm uma lista de dispositivos, e uma pasta removida por trás deles deixa entradas a apontar para nada.

## O que o LightMac faz com simuladores

O LightMac trata um dispositivo simulador como frio, e a sua Limpeza com um clique só leva um quando o seu runtime foi removido, por isso já não consegue arrancar. Todos os outros dispositivos esperam que escolha, porque pode conter apps e dados que quer. Um dispositivo que o LightMac remove vai para o Lixo, e Anular repõe-o.

Ficheiros de simulador mais pequenos são cache simples. A pasta `data/tmp` de cada dispositivo e `~/Library/Logs/CoreSimulator` são lixo. `CoreSimulator/Caches`, os simuladores de playground em `~/Library/Developer/XCPGDevices` e os simuladores de pré-visualização SwiftUI em `~/Library/Developer/Xcode/UserData/Previews` são caches que a limpeza da app leva, mesmo usadas recentemente. O comando `clm` espera até estarem sem uso há 3 dias. Um simulador desse runtime reconstrói a sua cache da próxima vez que arrancar. A lista completa está em [O que o LightMac limpa](/pt/safety/).

As pastas Xcode vizinhas seguem regras diferentes. [DerivedData](/pt/folders/xcode-deriveddata/) é saída de compilação que volta na próxima compilação, e [suporte de dispositivos](/pt/folders/xcode-device-support/) volta quando um dispositivo com essa versão do SO se liga. Quanto tempo espera cada uma, veja [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Apple, [Transferir e instalar componentes adicionais do Xcode](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Definições de Componentes, o valor de armazenamento recuperável, e apagar um runtime.
- Apple, [Gerir os seus dispositivos simulados e físicos no Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Adicionar e remover simuladores.
- `xcrun simctl help delete`, `xcrun simctl runtime help` e `xcrun simctl help create`, executados com o Xcode 27.3 no macOS. As opções de apagamento e de runtime citadas acima.
