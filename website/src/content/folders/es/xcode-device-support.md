---
title: "¿Puedo eliminar iOS DeviceSupport de Xcode? Qué contiene y qué vuelve"
description: Sí. Las carpetas DeviceSupport son copias de símbolos de dispositivos que conectaste. Xcode las vuelve a copiar, lentamente, la próxima vez que se conecte esa versión del SO.
date: 2026-12-18
path: ~/Library/Developer/Xcode/iOS DeviceSupport
safe: Sí. Contiene archivos de símbolos para dispositivos que conectaste, no tus proyectos ni tus archives.
comesBack: Sí, se vuelve a copiar desde el dispositivo la próxima vez que se conecte uno con esa versión del SO. La primera conexión después de eso es más lenta.
lightmac: La limpieza con un clic conserva la versión más reciente del SO por plataforma y se lleva las anteriores tras 60 días sin uso.
---

Sí, puedes eliminar `~/Library/Developer/Xcode/iOS DeviceSupport`. Es una caché de símbolos de depuración para los sistemas operativos de los dispositivos que has conectado a Xcode. Nada tuyo hay en ella. Si conectas de nuevo un dispositivo con esa versión del SO, los símbolos se vuelven a copiar, y esa primera conexión es lenta.

Apple no documenta esta carpeta, así que esta página dice solo para qué es la carpeta y qué observó LightMac. No promete detalles internos.

## ¿Qué hay en iOS DeviceSupport?

Una carpeta por versión del SO de un dispositivo que conectaste, más carpetas hermanas para las demás plataformas. Cada una contiene símbolos para ese SO, que Xcode usa cuando depuras una app en el dispositivo. Tu app llama a código del sistema que no está en tu proyecto, y esos símbolos lo describen.

| Carpeta | Plataforma |
| --- | --- |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | iPhone e iPad |
| `~/Library/Developer/Xcode/watchOS DeviceSupport` | Apple Watch |
| `~/Library/Developer/Xcode/tvOS DeviceSupport` | Apple TV |
| `~/Library/Developer/Xcode/visionOS DeviceSupport` | Apple Vision Pro |
| `~/Library/Developer/Xcode/macOS DeviceSupport` | Otros Mac en los que depuras |

No verás las cuatro en todos los Mac. Una carpeta existe solo para una plataforma de la que conectaste un dispositivo. En uno de nuestros Mac no existía ninguna, porque nunca se había conectado un dispositivo físico.

## ¿Es seguro eliminar DeviceSupport?

Sí. Estos archivos son copias, y el dispositivo es el original. Si una versión del SO es vieja y no tienes ningún dispositivo que la ejecute, puede que nunca necesites la carpeta de nuevo. Si la necesitas, Xcode la vuelve a obtener. El coste habitual es una espera mientras Xcode prepara el dispositivo para depurar.

Cierra Xcode antes de vaciar la carpeta a mano. Así evitas que Xcode escriba dentro de una carpeta que estás eliminando.

## ¿Cuánto espacio puedo recuperar?

Contiene una carpeta por cada versión del SO que conectaste, así que un teléfono actualizado a lo largo de varias versiones puede dejar varias. Comprueba el tamaño de la tuya antes de decidir:

```
du -sh ~/Library/Developer/Xcode/*DeviceSupport
```

Ese comando solo lee. Las carpetas de versiones para las que ya no tienes ningún dispositivo son las que merece la pena eliminar. La versión más reciente es la que más probablemente necesitarás en tu próxima conexión.

## Qué hace LightMac con DeviceSupport

LightMac conserva la versión más reciente del SO en cada carpeta de plataforma y la deja en paz. Las versiones anteriores van en la limpieza con un clic cuando llevan 60 días sin uso. Sus cachés de símbolos van tras 3 días. Todo lo eliminado va a la Papelera, y Deshacer lo devuelve.

Esa regla conserva la carpeta que probablemente usarás y vacía las que ya superaste. La lista de lo que Limpiar puede llevarse está en [Qué limpia LightMac](/es/safety/).

## ¿Es DeviceSupport lo mismo que los simuladores o los archives?

No. DeviceSupport es para dispositivos físicos. Los [simuladores](/es/folders/xcode-simulators/) son una carpeta aparte, y un dispositivo simulador contiene aplicaciones y datos que no vuelven. Los [archives](/es/folders/xcode-archives/) son compilaciones que distribuiste, y Apple dice que las conserves. De los tres, DeviceSupport es el que vuelve solo.

Cuánto tarda en volver cada carpeta de desarrollador está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Apple, [Building your app to include debugging information](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information). Qué son los símbolos de depuración y por qué la depuración los necesita.
- Apple, [Managing your simulated and physical devices in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Emparejar dispositivos físicos con Xcode.
- Apple no publica ninguna página sobre las propias carpetas DeviceSupport. Los nombres de las carpetas y las hermanas por plataforma proceden de comprobar nuestros propios Mac y las reglas de LightMac.
