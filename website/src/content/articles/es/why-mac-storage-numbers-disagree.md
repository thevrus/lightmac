---
title: Por qué el almacenamiento del Mac sigue lleno después de eliminar archivos
description: La Papelera, el espacio purgable y una imagen de disco escasa cambian cada uno lo que significa "libre". Aquí está qué número de almacenamiento de tu Mac puedes liberar realmente hoy.
date: 2026-12-10
updated: 2026-12-11
---

El almacenamiento puede llamar "usado" a tres cosas distintas. Solo una es espacio que puedes liberar hoy. La Papelera aún retiene sus archivos. El espacio purgable se cuenta como disponible y como usado. Una imagen de disco escasa puede parecer tan grande como su límite mientras usa mucho menos. Léelas por separado.

## ¿Por qué eliminar archivos no liberó ningún espacio?

Mover un archivo a la Papelera no libera el disco. [Apple dice que el espacio vuelve cuando vacías la Papelera.](https://support.apple.com/en-us/102624) Hasta entonces Almacenamiento hace bien en seguir contando esos archivos, y una limpieza que se detuvo en la Papelera no ha terminado el trabajo que la cifra en pantalla implica.

Mira en la Papelera antes de vaciarla. El sentido de esa espera es que puedes devolver un archivo. LightMac pone ahí lo que elimina, así que "liberado" en la app es espacio que vuelve cuando se vacía la Papelera, no cuando termina la limpieza. A los 7 días, LightMac elimina lo que movió Limpiar, salvo que lo desactives en Ajustes.

## ¿Por qué un instalador dice que el disco está lleno cuando Finder muestra hueco?

[Apple separa dos palabras que la gente trata como una.](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac) El espacio libre está físicamente abierto. El espacio disponible es espacio libre más cachés purgables. Los mismos bytes pueden estar disponibles y usados a la vez.

Por eso Finder puede parecer espacioso mientras un instalador dice que el disco está lleno. El instalador pidió espacio físicamente libre. Almacenamiento respondió con espacio disponible, purgable incluido. Ninguna cifra es un fallo. Son respuestas a preguntas distintas.

No vacías "purgable" como una carpeta. macOS lo descarta cuando una descarga, una copia o una instalación necesita el hueco. Perseguirlo con un limpiador, como si fuera un montón de basura con una ruta, es como la gente acaba eliminando algo que nunca fue una caché. Qué no tocar mientras haces hueco real está en [Qué nunca debe eliminar un limpiador de Mac](/es/articles/what-a-mac-cleaner-must-never-delete/).

## ¿Cómo elimino las instantáneas locales de Time Machine?

Time Machine guarda instantáneas locales en el Mac para que puedas restaurar un archivo cuando el disco de copia está desconectado. [La página de Apple](https://support.apple.com/en-us/102154), actualizada el 6 de julio de 2026, dice que el disco de arranque recibe una instantánea unas cada hora, conservada 24 horas, más una instantánea de la última copia correcta hasta que se necesita espacio, más una tomada antes de una actualización de macOS.

La misma página dice que tu Mac cuenta el espacio de instantáneas como almacenamiento disponible. No se supone que las instantáneas bloqueen una descarga, una copia o una instalación. Time Machine las elimina a medida que envejecen, y cuando otra cosa necesita el espacio. En un disco con mucho espacio libre, se les permite quedarse.

Si las quieres fuera ahora, los pasos propios de Apple no usan Terminal. Abre los ajustes de Time Machine (Ajustes del Sistema, General, Time Machine en macOS Ventura y posterior). Haz clic en Opciones, elige Manualmente en Frecuencia de copia de seguridad, y haz clic en OK. Espera unos minutos. Vuelve a activar el horario. Time Machine aún recuerda los discos de copia.

Puedes mirar primero. En Utilidad de Discos, elige Vista, luego Mostrar instantáneas APFS, y selecciona el volumen de arranque. La tabla tiene una columna Tipo. Una instantánea de Time Machine y una instantánea del sistema no son la misma fila. Este artículo no dará un comando que elimine cada instantánea del disco. Enumerarlas basta para ver si existe alguna:

```
tmutil listlocalsnapshots /
```

Ese comando solo lee.

## ¿Por qué Docker.raw es tan grande?

Docker Desktop guarda los contenedores e imágenes Linux en una imagen de disco en el Mac. [La FAQ de Docker para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) dice que otras herramientas pueden mostrar el tamaño máximo de ese archivo, no el espacio que usa. Settings, Resources, Advanced muestra ambas cifras: el techo, y lo que la imagen consume realmente.

Finder suele ser la herramienta que muestra el techo. Un archivo que ahí parece enorme puede estar usando una fracción de eso. Eliminarlo en Finder tira la máquina Linux: imágenes, contenedores y volúmenes. Bajar el tamaño máximo hace lo mismo. Docker dice que la imagen actual se elimina, y todo lo que hay en ella se va con ella.

Para ver qué es realmente recuperable, pregunta a Docker, desde una ventana normal de Terminal:

```
docker system df
```

`docker system prune` elimina contenedores detenidos, redes sin usar, imágenes colgantes y caché de compilación. Pregunta primero. No elimina volúmenes salvo que añadas una opción que este artículo no añadirá, porque los volúmenes contienen bases de datos y otros datos que querías conservar. Cerrar Docker cuando terminas con él es la pregunta de velocidad, tratada en [¿Por qué mi Mac va lento?](/es/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## En qué número actuar

| Qué estás mirando | Qué incluye | Qué puedes hacer hoy |
| --- | --- | --- |
| Almacenamiento, tras una limpieza que usó la Papelera | Archivos que aún están en la Papelera | Abre la Papelera, compruébala, vacíala |
| Espacio disponible, mayor que el espacio libre | Espacio libre más cachés purgables e instantáneas locales | Deja que macOS entregue ese espacio cuando algo lo necesite |
| Un archivo enorme en Finder, una imagen de disco de Docker | El tamaño máximo de la imagen, que puede estar muy por encima de los bytes usados | Lee el tamaño real en los ajustes de Docker. Haz la poda dentro de Docker |

Si el disco de arranque está genuinamente lleno, y el Mac va lento por eso, ese es un problema distinto de una cifra que solo parece llena. Las comprobaciones para un Mac lento están en el artículo enlazado arriba.

## Fuentes

- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Actualizado el 16 de octubre de 2026. La Papelera retiene los bytes hasta que la vacías.
- Apple, [Find and delete files on your Mac](https://support.apple.com/guide/mac-help/find-and-delete-files-on-your-mac-syspf5a64aa6/mac). Espacio libre y espacio disponible.
- Apple, [About Time Machine local snapshots](https://support.apple.com/en-us/102154). Actualizado el 6 de julio de 2026. Cuánto duran las instantáneas, y cómo dice Apple que se eliminen.
- Apple, [View APFS snapshots in Disk Utility](https://support.apple.com/guide/disk-utility/view-apfs-snapshots-dskuf82354dc/mac).
- Docker Docs, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Tamaño máximo frente a espacio consumido, y qué elimina bajar el límite.
