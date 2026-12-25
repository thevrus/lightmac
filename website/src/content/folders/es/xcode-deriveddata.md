---
title: "¿Puedo eliminar DerivedData de Xcode? Qué contiene y qué cuesta"
description: Sí. ~/Library/Developer/Xcode/DerivedData es salida de compilación. Eliminarla cuesta una compilación completa y un índice nuevo por proyecto, y nada tuyo hay en ella.
date: 2026-12-18
path: ~/Library/Developer/Xcode/DerivedData
safe: Sí. Contiene salida de compilación, índices y registros. Tu código fuente, tu historial git y tus archives no están en ella.
comesBack: Todo excepto los registros viejos de compilación y pruebas. La siguiente compilación de cada proyecto es una compilación completa, y la indexación empieza de cero.
lightmac: Limpiar en la app se lleva DerivedData, también carpetas recientes si Xcode está cerrado. La carpeta de un proyecto eliminado se va de inmediato.
measured: 1.6 MB en la carpeta por defecto, y 1.4 GB de la misma clase de salida dentro de un paquete Swift (diciembre de 2026)
---

Sí, puedes eliminar DerivedData de Xcode. `~/Library/Developer/Xcode/DerivedData` es donde Xcode pone lo que compila: productos compilados, el índice de código, registros de compilación y checkouts de paquetes Swift. Nada de ello es código fuente. Elimínalo y la siguiente compilación de cada proyecto empieza desde cero. Ese es todo el coste.

## ¿Qué hay dentro de DerivedData?

Una carpeta por proyecto, nombrada con el nombre del proyecto más un hash, como `MyApp-abcdefghijklmnop`. Dentro de cada una:

| Carpeta | Qué contiene |
| --- | --- |
| `Build` | Aplicaciones compiladas, frameworks y archivos objeto intermedios |
| `Index.noindex` | El índice detrás del autocompletado de código, ir a la definición y la búsqueda |
| `Logs` | Registros de compilación, pruebas y ejecución, los del navegador de informes de Xcode |
| `SourcePackages` | Paquetes Swift descargados y artefactos binarios descargados |

Junto a las carpetas de proyecto están cachés compartidas, como `ModuleCache.noindex` y `CompilationCache.noindex`. Todos los proyectos las usan, y la siguiente compilación las vuelve a llenar.

## ¿Es seguro eliminar DerivedData?

Sí. Salvo los registros viejos de compilación y pruebas, no se pierde nada ahí: una compilación lo escribe todo de nuevo. Cierra Xcode primero si la vacías en Finder. Si no, Xcode puede estar escribiendo en la carpeta que acabas de eliminar.

Xcode 27 añadió un elemento de menú Delete Derived Data, que vacía la carpeta del proyecto que tienes abierto. En el [laboratorio de Xcode de la WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), el equipo de Xcode dio dos buenas razones para usarlo: te quedas sin disco, o una compilación está atascada. También dijeron que vaciarla para corregir un fallo suele ser rodear un error, y que un fallo que sigue volviendo merece un informe de error.

## ¿Cómo elimino DerivedData?

Tres formas, de la más acotada a la más amplia:

1. En Xcode 27, usa Delete Derived Data para el proyecto abierto.
2. Para ver la carpeta, ve a Xcode > Settings > Locations y haz clic en la flecha junto a la ruta de Derived Data.
3. Para vaciarlo todo, cierra Xcode y ejecuta:

```
rm -rf ~/Library/Developer/Xcode/DerivedData
```

Ese comando se salta la Papelera. Arrastrar la carpeta a la Papelera en Finder hace lo mismo y se puede deshacer.

## ¿Por qué mi carpeta DerivedData está casi vacía?

En uno de nuestros Mac la carpeta por defecto contenía 1.6 MB, que eran solo dos cachés compartidas. La salida de compilación estaba en otro sitio. Un paquete Swift compilado en Terminal puso 1.4 GB en su propia carpeta `.build/out`, dispuesta como DerivedData con `Intermediates.noindex`, `Products` y `ModuleCache.noindex`. `swift build --help` nombra la razón: el motor de compilación por defecto es ahora Swift Build, el mismo motor que usa Xcode, y escribe dentro de la carpeta `.build` del paquete. Un script de compilación que pasa `xcodebuild -derivedDataPath <folder>` hace lo mismo a propósito.

Vaciar `~/Library/Developer/Xcode/DerivedData` no toca ninguna de esas carpetas. Antes de decidir que tu caché de compilación es pequeña, busca en tus proyectos carpetas `.build` y carpetas llamadas `DerivedData`.

## ¿Eliminar DerivedData hace Xcode más rápido?

No por sí solo. La primera compilación después es más lenta, porque nada está en caché. Las compilaciones posteriores van a la velocidad habitual. Lo que vaciarla puede corregir es un estado roto: resultados de índice obsoletos, una compilación que falla hasta empezar de cero, o vistas previas que se niegan a actualizarse. Si ese no es tu problema, la única ganancia es espacio en disco.

## Qué hace LightMac con DerivedData

LightMac lee a qué proyecto pertenece cada carpeta DerivedData. Cuando el proyecto ya no está en disco, nada reconstruirá jamás esa carpeta, así que entra en la limpieza con un clic de inmediato. Cuando el proyecto sí existe, Limpiar en la app deja en paz una carpeta usada hace poco mientras Xcode está abierto. Con Xcode cerrado puede llevarse la carpeta de un proyecto reciente, y la siguiente compilación será completa. La orden `clm` espera a que la carpeta lleve 3 días sin uso. Todo lo que LightMac elimina va a la Papelera, y Deshacer lo devuelve. La lista completa de lo que puede limpiar está en [Qué limpia LightMac](/es/safety/).

Las demás carpetas grandes de Xcode funcionan de forma distinta. Los [simuladores](/es/folders/xcode-simulators/) contienen aplicaciones y datos que pusiste en ellos. El [soporte de dispositivos](/es/folders/xcode-device-support/) solo vuelve cuando conectas ese dispositivo de nuevo, y los [archives](/es/folders/xcode-archives/) nunca vuelven. Cuánto esperas tras eliminar cada carpeta de desarrollador está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), sesión 8013 de la WWDC26. El menú Delete Derived Data, y cuándo cree el equipo de Xcode que debes usarlo.
- Apple, página man `xcodebuild(1)` (`man xcodebuild` en Terminal). `-derivedDataPath` define la carpeta para los datos derivados.
- Swift, [Swift Build](https://github.com/swiftlang/swift-build), el motor de compilación detrás de Xcode y, por defecto, de `swift build`. Confirmado con `swift build --help` en Swift 6.4.
