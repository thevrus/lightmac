---
title: "Posso apagar Arquivos Xcode? Porque a Apple diz para guardar compilações enviadas"
description: Só se a compilação não estiver na App Store nem no TestFlight. A Apple diz para guardar o arquivo de cada compilação que distribui, porque os relatórios de falhas precisam do seu dSYM.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Só para compilações que nunca enviou. A Apple diz para reter o arquivo de cada compilação que distribui.
comesBack: Não. Um arquivo é uma compilação que fez uma vez. Recompilar o mesmo código fonte mais tarde não dá o mesmo dSYM.
lightmac: Só revisão, nunca com um clique. O LightMac lista arquivos, e também ficheiros .xcarchive dentro de projetos, para si decidir.
---

Só se nunca enviou essa compilação. `~/Library/Developer/Xcode/Archives` contém os arquivos que fez com Produto > Arquivar, e a instrução da Apple na documentação do Xcode é direta: «Tem de reter o arquivo Xcode de cada compilação da sua app que distribui.» Ao contrário da maioria das pastas de programador, nada volta a fazer um arquivo.

## O que está num arquivo Xcode?

Um arquivo é uma compilação da sua app com a sua informação de depuração, guardada como um pacote `.xcarchive`. [Criar um arquivo da sua app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app), da Apple, diz que quando distribui, o Xcode volta a empacotar o conteúdo do arquivo para o método que escolher. Quando arquiva, [o Xcode reúne todos os binários e ficheiros `dSYM`](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) da sua app e guarda-os dentro dele.

Vê-os no organizador de Arquivos: Janela > Organizador, escolha a sua app, e clique em Arquivos em Produtos. Os ficheiros ficam no caminho acima, por isso o Finder também os mostra.

## Porque diz a Apple para guardar arquivos?

Por causa dos relatórios de falhas. Um binário e o seu ficheiro `dSYM` estão ligados por um UUID de compilação, e os dois são compatíveis só quando os UUIDs são idênticos. Compile o mesmo código fonte outra vez com uma versão diferente do Xcode ou definições de compilação diferentes e os UUIDs não correspondem. A página da Apple diz para guardar «os ficheiros `dSYM` das compilações específicas que distribui».

Sem o dSYM correspondente, um relatório de falhas é uma lista de endereços hexadecimais. O Xcode acrescenta nomes de símbolos aos relatórios de falhas quando os ficheiros `dSYM` corretos estão no Mac. A Apple também diz que, sem o arquivo, «pode não conseguir diagnosticar um problema a partir de relatórios de falhas.»

## Que arquivos é seguro apagar?

| Arquivo | Seguro apagar? |
| --- | --- |
| Uma compilação que nunca carregou nem exportou | Normalmente sim |
| Uma compilação no TestFlight ou na App Store | Guarde, salvo se guardou os seus dSYMs noutro local |
| A compilação mais recente de cada versão enviada | Guarde |
| Uma compilação de uma versão que ninguém pode ainda correr | Decisão sua |

Se carregou símbolos com uma compilação, o App Store Connect pode acrescentar nomes de símbolos aos relatórios de falhas que entrega ao organizador de Falhas. Também pode selecionar um arquivo no organizador de Arquivos e transferir símbolos de depuração para dentro dele, segundo [a ajuda Xcode da Apple](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), o que ajuda se o arquivo que ainda tem os não tiver.

Verifique um dSYM face a um binário antes de deitar fora o arquivo:

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

UUIDs correspondentes significam que o par pertence um ao outro.

## Apagar um arquivo liberta muito espaço?

Depende da app. Cada arquivo carrega uma compilação completa e os seus símbolos, por isso a pasta cresce com cada versão que envia. Verifique-a antes de decidir, uma vez que o comando só lê:

```
du -sh ~/Library/Developer/Xcode/Archives
```

Não tínhamos pasta Arquivos no Mac que medimos, por isso esta página não dá tamanho.

## O que o LightMac faz com arquivos

O LightMac nunca leva um arquivo com um clique. Os arquivos estão no nível de revisão: listados para os poder ver, e removidos só quando escolher. Isso abrange `~/Library/Developer/Xcode/Archives` e qualquer `.xcarchive` dentro de um projeto. Qualquer coisa que remover vai para o Lixo, e Anular repõe-na, mas um arquivo que esvaziou do Lixo não volta. O que Limpar pode levar está listado em [O que o LightMac limpa](/pt/safety/).

Outras pastas Xcode são mais seguras de limpar. [DerivedData](/pt/folders/xcode-deriveddata/) é reconstruído pela próxima compilação, e [o suporte de dispositivos](/pt/folders/xcode-device-support/) é copiado outra vez quando um dispositivo se liga. Quanto tempo espera cada uma: [Ficheiros de programador num Mac: o que pode apagar e o que volta](/pt/articles/what-developer-files-on-a-mac-come-back/).

## Fontes

- Apple, [Compilar a sua app para incluir informação de depuração](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). UUIDs de compilação, guardar ficheiros dSYM, e a instrução para reter cada arquivo distribuído.
- Apple, [Criar um arquivo da sua app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). O que é um arquivo e o organizador de Arquivos.
- Apple, [Diagnosticar problemas com relatórios de falhas e registos de dispositivos](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Reter o arquivo antes de distribuir.
- Apple, [Transferir símbolos de depuração](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). O Xcode insere ficheiros dSYM no arquivo selecionado.
