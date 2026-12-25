---
title: "¿Puedo eliminar los simuladores de Xcode? Dispositivos frente a runtimes, sin riesgo"
description: Sí, pero dos cosas distintas se esconden bajo un mismo nombre. Los dispositivos contienen tus apps de prueba y tus datos. Los runtimes son las imágenes grandes del SO, y Xcode puede descargarlas de nuevo.
date: 2026-12-18
path: ~/Library/Developer/CoreSimulator
safe: En su mayor parte. Un runtime es una descarga que puedes obtener de nuevo. Un dispositivo contiene aplicaciones y datos que pusiste en él, y esos no vuelven.
comesBack: Un runtime se descarga de nuevo desde Xcode. Un dispositivo eliminado se puede crear de nuevo, vacío. Sus aplicaciones y datos han desaparecido.
lightmac: La limpieza con un clic solo se lleva un simulador cuyo runtime fue eliminado, dado que ya no puede arrancar. Cualquier otro simulador espera.
measured: 23 GB en CoreSimulator/Devices en 6 simuladores de 2 runtimes (iOS 26.5 e iOS 27.0); el simulador más grande mide 6.07 GB y el más pequeño 2.35 GB, en Xcode 27.3 (diciembre de 2026)
---

Sí, puedes eliminar simuladores, pero "simulador" significa dos cosas, y se comportan de forma distinta. Un runtime es la imagen del sistema operativo, y Xcode la descarga de nuevo siempre que lo pides. Un dispositivo es un teléfono simulado con sus propias aplicaciones y datos. Eliminar un dispositivo se parece más a borrar un teléfono que a vaciar una caché.

## ¿Cuál es la diferencia entre un dispositivo simulador y un runtime?

Un runtime es el propio sistema iOS (o watchOS, tvOS, visionOS). Un dispositivo es un modelo, como un iPhone, configurado para ejecutarse en un runtime.

|  | Dispositivo | Runtime |
| --- | --- | --- |
| Qué es | Un teléfono simulado, con sus aplicaciones, ajustes y archivos | La imagen del SO que arranca el dispositivo |
| Dónde | `~/Library/Developer/CoreSimulator/Devices`, una carpeta por dispositivo | Gestionado por Xcode, no dentro de esa carpeta |
| Se pierde si se elimina | Tus aplicaciones de prueba y sus datos | Nada en el runtime. Los dispositivos creados sobre él dejan de arrancar hasta que lo reinstalas, y la limpieza de LightMac se los lleva entonces |
| Eliminar con | Device Hub, o `simctl delete` | Xcode > Settings > Components, o `simctl runtime delete` |

En uno de nuestros Mac la carpeta Devices ocupaba 23 GB en 6 simuladores de 2 runtimes. El simulador más grande medía 6.07 GB y el más pequeño 2.35 GB. `xcrun simctl runtime list` mostraba los dos runtimes como imágenes de disco separadas, así que esos 23 GB no los incluían.

## ¿Cómo elimino los runtimes sin uso?

En Xcode, elige Xcode > Settings y haz clic en Components. La [documentación de Apple](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components) dice que Xcode muestra cada componente instalado con el almacenamiento que puedes recuperar. Bajo Other Installed Platforms, haz clic en el botón de información junto a un runtime y haz clic en Delete. Para recuperar uno, usa el botón Get, o Add Platforms para una versión anterior.

Desde Terminal, enumera primero. Enumerar solo lee:

```
xcrun simctl runtime list
```

`xcrun simctl runtime help` muestra las opciones de eliminación: un runtime concreto, `--notUsedSinceDays <days>`, `--unusable` o `--outdated`. También tiene `--dry-run`, que imprime qué se eliminaría y no elimina nada. Ejecuta eso primero.

## ¿Qué hace simctl delete unavailable?

Elimina los dispositivos simulador que el Xcode actual no puede ejecutar. `xcrun simctl help delete` lo describe como eliminar "devices that are not supported by the current Xcode SDK". Después de eliminar un runtime, los dispositivos creados sobre él se quedan sin forma de arrancar, y este comando los limpia.

```
xcrun simctl list devices
xcrun simctl delete unavailable
```

El primer comando muestra qué dispositivos están marcados como no disponibles. El mismo texto de ayuda enumera otras dos formas. `unused-default` elimina los dispositivos por defecto que nunca se usaron, y `all` elimina cada dispositivo. Un dispositivo eliminado así ha desaparecido. Sus aplicaciones y datos no vuelven.

## ¿Es seguro eliminar un dispositivo simulador?

Es seguro para tu Mac y para tu código fuente. Nada en un dispositivo es código fuente. Lo que pierdes es lo que configuraste en él: una cuenta de prueba con sesión iniciada, una base de datos rellenada a mano, un estado de app sembrado. Si lo reconstruyes desde un script, eliminarlo no cuesta nada. Si no, conserva el dispositivo.

Siempre puedes crear uno nuevo. Device Hub, que Apple documenta en [Gestionar tus dispositivos simulados y físicos](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub), crea un simulador para cualquier runtime instalado, o `xcrun simctl create <name> <device type> [<runtime>]` hace lo mismo. El nuevo dispositivo empieza vacío.

No arrastres la carpeta CoreSimulator a la Papelera a mano. Xcode y `simctl` mantienen una lista de dispositivos, y una carpeta eliminada a sus espaldas deja entradas que apuntan a nada.

## Qué hace LightMac con los simuladores

LightMac trata un dispositivo simulador como cold, y su limpieza con un clic solo se lleva uno cuando su runtime ha sido eliminado, así que ya no puede arrancar. Cualquier otro dispositivo espera a que elijas, porque puede contener aplicaciones y datos que quieres. Un dispositivo que LightMac elimina va a la Papelera, y Deshacer lo devuelve.

Los archivos de simulador más pequeños son caché simple. La carpeta `data/tmp` de cada dispositivo y `~/Library/Logs/CoreSimulator` son basura. `CoreSimulator/Caches`, los simuladores de playground en `~/Library/Developer/XCPGDevices` y los simuladores de vista previa de SwiftUI en `~/Library/Developer/Xcode/UserData/Previews` son cachés que Limpiar en la app se lleva, también las usadas hace poco. La orden `clm` espera a que lleven 3 días sin uso. Un simulador de ese runtime reconstruye su caché la próxima vez que arranca. La lista completa está en [Qué limpia LightMac](/es/safety/).

Las carpetas vecinas de Xcode siguen reglas distintas. [DerivedData](/es/folders/xcode-deriveddata/) es salida de compilación que vuelve en la siguiente compilación, y el [soporte de dispositivos](/es/folders/xcode-device-support/) vuelve cuando se conecta un dispositivo con esa versión del SO. Para saber cuánto espera cada una, consulta [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Apple, [Downloading and installing additional Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components). Ajustes de Components, la cifra de almacenamiento recuperable, y eliminar un runtime.
- Apple, [Managing your simulated and physical devices in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub). Añadir y eliminar simuladores.
- `xcrun simctl help delete`, `xcrun simctl runtime help` y `xcrun simctl help create`, ejecutados con Xcode 27.3 en macOS. Las opciones de delete y runtime citadas arriba.
