---
title: Qué son los Datos del sistema en tu Mac y cómo reducirlos
description: Datos del sistema es la fila de resto en un Mac, no una carpeta que puedas vaciar. Aquí está el mapa de lo que hay realmente en ella, y qué parte puedes tocar.
date: 2026-12-10
updated: 2026-12-11
---

Datos del sistema es la fila de resto, y la reduces una carpeta cada vez. [Apple dice que no puedes gestionar esa categoría como categoría.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Contiene registros, cachés, archivos de memoria virtual, fuentes, complementos y soporte de apps. El tamaño cambia con el estado del Mac. Tratas con las carpetas reales dentro de ella. Un limpiador que marca toda la fila a la vez no sabe qué archivo significa.

## ¿Qué son los Datos del sistema en un Mac?

[El artículo de almacenamiento de Apple](https://support.apple.com/en-us/102624) llama Datos del sistema, a veces etiquetado Otro, al espacio usado por archivos de Apple y de terceros que no caben en Aplicaciones, Documentos, Fotos ni en las demás filas nombradas. La categoría es una medición. No es una carpeta en Finder con ese nombre.

La pantalla Mi Mac de LightMac, ¿Qué son los Datos del sistema?, mide las carpetas siguientes en este Mac. No elimina nada. La limpieza con un clic aun así solo se lleva elementos basura, sin uso desde hace un tiempo y sin uso desde hace unos días, cada uno con una ruta.

| Qué acabó en la fila | Quién debe tocarlo | Dónde está el detalle |
| --- | --- | --- |
| Cachés y registros | Tú, cuando sepas que la app las reconstruye | Abajo, y la página de desarrollador para carpetas de compilación |
| La Papelera, espacio purgable, instantáneas locales | Sobre todo macOS. Vacías la Papelera tú mismo | [Por qué el almacenamiento del Mac sigue lleno después de eliminar archivos](/es/articles/why-mac-storage-numbers-disagree/) |
| Copias de seguridad de iPhone e iPad | Tú, desde la lista de copias de Finder, no por nombre de carpeta | Abajo |
| Docker, Xcode, simuladores, carpetas de paquetes | Tú, sabiendo qué vuelve | [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/) |
| Archivos de soporte de apps que ya eliminaste | Tú, emparejado por bundle id | [Qué queda tras eliminar una app de Mac](/es/articles/what-remains-after-you-delete-a-mac-app/) |
| `/System`, swap, hogares de otros usuarios | Déjalos | Abajo |

## ¿Es seguro eliminar cachés y registros?

Sí para `~/Library/Caches` y `~/Library/Logs`. No para Application Support. `~/Library/Caches` y `~/Library/Logs` son el contenido ordinario de esta fila. Se supone que una app sobrevive a perder una caché. El siguiente inicio es más lento mientras la reconstruye. Ese intercambio es espacio en disco por una espera, y no hace el Mac más rápido. Cuándo un Mac lento y un disco lleno son problemas distintos está en [¿Por qué mi Mac va lento?](/es/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

Application Support se archiva en la misma fila vaga y no es una caché. Una base de datos ahí dentro puede ser la única copia de tu correo, tus chats o una biblioteca. Esos se quedan. La lista está en [Qué nunca debe eliminar un limpiador de Mac](/es/articles/what-a-mac-cleaner-must-never-delete/).

## Instantáneas, la Papelera y espacio que está libre y usado a la vez

Tres cosas inflan esta fila sin ser un montón de basura que puedas arrastrar fuera.

Los archivos en la Papelera aún cuentan hasta que la vacías. Las instantáneas locales de Time Machine se cuentan como almacenamiento disponible, y Apple las elimina cuando envejecen o cuando algo necesita el hueco. El espacio purgable puede aparecer como usado y como disponible. Los mismos bytes, dos respuestas.

Nada de eso se corrige eliminando una carpeta llamada Datos del sistema, porque no hay ninguna. Las cifras separadas, y la forma propia de Apple de descartar instantáneas locales, están en [Por qué el almacenamiento del Mac sigue lleno después de eliminar archivos](/es/articles/why-mac-storage-numbers-disagree/).

## ¿Cómo elimino copias de seguridad viejas de iPhone en un Mac?

Finder guarda las copias en `~/Library/Application Support/MobileSync/Backup/`. [La página de Apple](https://support.apple.com/en-us/108809), actualizada el 20 de octubre de 2026, te dice que abras esa carpeta desde Ir > Ir a la carpeta. Cada copia es un directorio nombrado con un identificador largo, no el nombre del teléfono. Por eso no eliges una en Finder y la tiras.

Conecta el dispositivo, selecciónalo en la barra lateral de Finder, abre General y haz clic en Gestionar copias de seguridad. La lista muestra el dispositivo y la fecha. Elimina, o archiva si quieres evitar que esa copia sea sustituida. Apple dice que una copia eliminada no se puede recuperar. Eliminarla no quita nada del propio teléfono.

Una copia de un teléfono que ya no tienes, y cuyos datos viven en el teléfono que usas ahora, es la que está usando esta fila para nada. La copia más reciente de un teléfono que aún usas es la que conservas, salvo que iCloud ya tenga una copia actual.

## Docker, Xcode y las apps que eliminaste

DerivedData, los símbolos de dispositivos, los runtimes de simulador, `node_modules` y la imagen de disco de Docker son lo bastante grandes para dominar Datos del sistema en un Mac de desarrollador. No son una clase de archivo. Algunos se reconstruyen en la siguiente compilación. Los archives, los volúmenes de Docker y un proyecto sin lockfile no. Ese reparto es [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

Los archivos de soporte, los ayudantes de inicio de sesión y un registro de Homebrew pueden quedarse aquí después de que la propia app esté en la Papelera. Empárejalos por bundle id, y deja una carpeta que otra app instalada aún usa. Esa comprobación es [Qué queda tras eliminar una app de Mac](/es/articles/what-remains-after-you-delete-a-mac-app/).

## Qué dejas en paz

`/System` es macOS. La swap y la imagen de reposo son los archivos de memoria virtual que Apple incluye en esta categoría. Existen porque el Mac funciona. Eliminarlos no es una limpieza, y un limpiador que los ofrece apunta a lo equivocado.

Las carpetas personales de otros usuarios son sus archivos. Las fuentes que instalaste a propósito son tuyas. Un complemento que una app que aún usas carga al arrancar es de esa app, aunque la barra de almacenamiento lo archivara bajo Datos del sistema.

## ¿Por qué creció Datos del sistema tras una actualización de macOS?

La gente informa de que Datos del sistema salta justo después de una actualización, en hilos de Apple Community como [700 GB tras la actualización a Tahoe 26.2](https://discussions.apple.com/thread/256239409) y [150 GB](https://discussions.apple.com/thread/256265577). Dos cosas que Apple documenta ocurren en ese momento. Time Machine [toma una instantánea local antes de una actualización de macOS](https://support.apple.com/en-us/102154), y se queda en el disco hasta que Time Machine la elimina. Spotlight [vuelve a indexar tras una actualización de software](https://support.apple.com/en-us/102321), lo que con muchos datos puede llevar horas o días. Apple no dice que ninguna de las dos explique un salto de ese tamaño.

Deja el Mac un día conectado a la corriente y lee la barra de nuevo. Si sigue grande, `tmutil listlocalsnapshots /` muestra si hay instantáneas. Solo lee. Los pasos de Apple para descartarlas están en [Por qué el almacenamiento del Mac sigue lleno después de eliminar archivos](/es/articles/why-mac-storage-numbers-disagree/).

## Por qué la cifra cambia cuando no eliminaste nada

Apple dice que la categoría varía con el estado actual del Mac. Un reinicio descarta archivos temporales. [Arrancar en modo seguro](https://support.apple.com/en-us/102624) vacía algunas cachés del sistema, que se crean de nuevo mientras trabajas. Las instantáneas envejecen solas. La barra puede reducirse sin que intervenga ningún limpiador, y puede volver a crecer el mismo día porque una app reconstruyó una caché o Time Machine tomó otra instantánea.

Si la cifra es grande, abre la fila que coincide con la tabla. Cambia esa única cosa. Lee la barra de nuevo después de que haya tenido tiempo de recalcular. El recálculo no es instantáneo, y una segunda pasada a "Datos del sistema" como botón único no lo hará instantáneo.

## Fuentes

- Apple, [Change Storage settings on Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Datos del sistema no se puede gestionar como categoría. Incluye registros, cachés, archivos de VM, fuentes, soporte de apps y complementos, y cambia con el estado del Mac.
- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Actualizado el 16 de octubre de 2026. Datos del sistema (u Otro) es todo lo que no pertenece a una categoría más específica. El modo seguro vacía algunas cachés del sistema.
- Apple, [About Time Machine local snapshots](https://support.apple.com/en-us/102154). Actualizado el 6 de julio de 2026. Se toma una instantánea antes de una actualización de macOS.
- Apple, [About Spotlight indexing](https://support.apple.com/en-us/102321). Actualizado el 25 de agosto de 2026. La indexación se ejecuta de nuevo tras una actualización de software.
- Apple Community, [System Data 700GB after Tahoe 26.2 upgrade](https://discussions.apple.com/thread/256239409) y [How to fix System Data taking up 150GB?](https://discussions.apple.com/thread/256265577). Informes individuales, no una encuesta.
- Apple, [Locate and manage backups of your iPhone, iPad, and iPod touch](https://support.apple.com/en-us/108809). Actualizado el 20 de octubre de 2026. La ruta MobileSync, y eliminar una copia desde Finder. Una copia eliminada no se puede recuperar.
