---
title: "¿Puedo eliminar los Archives de Xcode? Por qué Apple dice que conserves las compilaciones distribuidas"
description: Solo si la compilación no está en la App Store ni en TestFlight. Apple dice que conserves el archive de cada compilación que distribuyes, porque los informes de fallos necesitan su dSYM.
date: 2026-12-18
path: ~/Library/Developer/Xcode/Archives
safe: Solo para compilaciones que nunca distribuiste. Apple dice que conserves el archive de cada compilación que distribuyes.
comesBack: No. Un archive es una compilación que hiciste una vez. Recompilar el mismo código después no da el mismo dSYM.
lightmac: Solo revisión, nunca con un clic. LightMac enumera los archives, y también los archivos .xcarchive dentro de los proyectos, para que decidas.
---

Solo si nunca distribuiste esa compilación. `~/Library/Developer/Xcode/Archives` contiene los archives que creaste con Product > Archive, y la instrucción de Apple en la documentación de Xcode es tajante: "You must retain the Xcode archive for each build of your app you distribute." Al contrario que en la mayoría de carpetas de desarrollador, nada vuelve a crear un archive.

## ¿Qué hay en un archive de Xcode?

Un archive es una compilación de tu aplicación con su información de depuración, guardada como un paquete `.xcarchive`. [Crear un archive de tu app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app) de Apple dice que, cuando distribuyes, Xcode reempaqueta el contenido del archive para el método que eliges. Cuando archivas, [Xcode recoge todos los binarios y archivos `dSYM`](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information) de tu app y los guarda dentro de él.

Los ves en el organizador Archives: Window > Organizer, eliges tu app y haces clic en Archives bajo Products. Los archivos están bajo la ruta anterior, así que Finder también los muestra.

## ¿Por qué dice Apple que conserves los archives?

Por los informes de fallos. Un binario y su archivo `dSYM` están ligados por un UUID de compilación, y los dos solo son compatibles cuando los UUID son idénticos. Compilas el mismo código de nuevo con otra versión de Xcode o con otros ajustes de compilación y los UUID no coinciden. La página de Apple dice que conserves "los archivos `dSYM` de las compilaciones concretas que distribuyes".

Sin el dSYM coincidente, un informe de fallos es una lista de direcciones hexadecimales. Xcode añade nombres de símbolos a los informes de fallos cuando los archivos dSYM correctos están en el Mac. Apple también dice que, sin el archive, "you might not be able to diagnose an issue from crash reports."

## ¿Qué archives es seguro eliminar?

| Archive | ¿Seguro eliminar? |
| --- | --- |
| Una compilación que nunca subiste ni exportaste | Normalmente sí |
| Una compilación en TestFlight o en la App Store | Conserva, salvo que guardaras sus dSYM en otro sitio |
| La última compilación de cada versión distribuida | Conserva |
| Una compilación de una versión que ya nadie puede ejecutar | Decisión tuya |

Si subiste símbolos con una compilación, App Store Connect puede añadir nombres de símbolos a los informes de fallos que entrega al organizador Crashes. También puedes seleccionar un archive en el organizador Archives y descargar símbolos de depuración dentro de él, según [la ayuda de Xcode de Apple](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html), lo que ayuda si al archive que aún tienes le faltan.

Comprueba un dSYM frente a un binario antes de tirar el archive:

```
dwarfdump --uuid MyApp.app.dSYM
dwarfdump --uuid MyApp.app/MyApp
```

Que los UUID coincidan significa que la pareja pertenece junta.

## ¿Eliminar un archive libera mucho espacio?

Depende de la app. Cada archive lleva una compilación completa y sus símbolos, así que la carpeta crece con cada versión que distribuyes. Compruébalo antes de decidir, ya que el comando solo lee:

```
du -sh ~/Library/Developer/Xcode/Archives
```

No teníamos ninguna carpeta Archives en el Mac que medimos, así que esta página no da ningún tamaño.

## Qué hace LightMac con los archives

LightMac nunca se lleva un archive con un clic. Los archives están en el nivel de revisión: enumerados para que puedas verlos, y eliminados solo cuando eliges. Eso cubre `~/Library/Developer/Xcode/Archives` y cualquier `.xcarchive` dentro de un proyecto. Todo lo que elimines va a la Papelera, y Deshacer lo devuelve, pero un archive que vaciaste desde la Papelera no vuelve. Lo que Limpiar puede llevarse está en [Qué limpia LightMac](/es/safety/).

Otras carpetas de Xcode son más seguras de vaciar. [DerivedData](/es/folders/xcode-deriveddata/) la reconstruye la siguiente compilación, y el [soporte de dispositivos](/es/folders/xcode-device-support/) se vuelve a copiar cuando se conecta un dispositivo. Cuánto espera cada una: [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Apple, [Building your app to include debugging information](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). UUID de compilación, conservar archivos dSYM, y la instrucción de retener cada archive distribuido.
- Apple, [Creating an archive of your app](https://developer.apple.com/documentation/xcode/creating-an-archive-of-your-app). Qué es un archive y el organizador Archives.
- Apple, [Diagnosing issues using crash reports and device logs](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs). Retener el archive antes de distribuir.
- Apple, [Download debug symbols](https://help.apple.com/xcode/mac/current/en.lproj/devef5928039.html). Xcode inserta archivos dSYM en el archive seleccionado.
