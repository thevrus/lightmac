---
title: "Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve"
description: DerivedData, los simuladores, node_modules y las imágenes de Docker en su mayoría vuelven. Los archives, los volúmenes y un lockfile ausente no. Aquí está la espera de cada uno.
date: 2026-12-10
updated: 2026-12-18
---

La mayoría de las grandes carpetas de desarrollador en un Mac vuelven. La pregunta útil es cuánto esperas, y qué carpetas no son una caché. DerivedData se reconstruye en la siguiente compilación. Un árbol `node_modules` vuelve desde un lockfile. Un archive de Xcode no vuelve. Tampoco un volumen de Docker, ni un proyecto sin lockfile.

## ¿Puedo eliminar DerivedData de Xcode?

Sí. `~/Library/Developer/Xcode/DerivedData` es salida de compilación: productos compilados, el índice, registros y checkouts de paquetes. Tu código fuente, tu historial git y tus archives no están en ella.

Xcode 27 añadió un elemento de menú Delete Derived Data. En el [laboratorio de Xcode de la WWDC26](https://developer.apple.com/videos/play/wwdc2026/8013/), un espectador dio las gracias al equipo por él, tras años eliminando la carpeta a mano. La respuesta del equipo de Xcode merece conservarse: quedarse sin disco es una razón real para hacerlo, y también lo es una compilación atascada. También dijeron que no creen que debas tener que hacerlo. Eliminarla suele ser un rodeo para un error, tuyo o suyo, y si el mismo fallo vuelve deberías enviarles un informe en lugar de convertirlo en costumbre.

Usa ese menú para el proyecto que tienes abierto. Si vacías la carpeta en Finder en su lugar, cierra Xcode primero. La siguiente compilación de cada proyecto es una compilación completa, y la indexación empieza de cero. Ese es todo el coste.

Si el proyecto mismo ya no existe, no hay nada que reconstruir. LightMac trata esa carpeta DerivedData como basura por esa razón. Una carpeta cuyo proyecto sigue en disco es el caso con la espera.

## ¿Puedo eliminar iOS DeviceSupport y los Archives de Xcode?

DeviceSupport, sí. Los archives, no. `~/Library/Developer/Xcode/iOS DeviceSupport` (y la carpeta de watchOS junto a ella) contiene símbolos de depuración para los dispositivos que has conectado. Conecta el mismo dispositivo de nuevo y Xcode los vuelve a copiar. Eso es una espera, no un archivo perdido.

Los archives son la otra carpeta de la misma zona, y no son una caché. Un archive es una compilación que exportaste o subiste. La nota de LightMac en esa fila es "Builds you shipped; keep the ones you may need to debug." Tira uno solo cuando estés seguro de que nunca necesitarás los símbolos de esa compilación. Nada lo recrea.

## ¿Puedo eliminar los simuladores de iOS?

Solo los que ya no pueden arrancar, salvo que sepas qué hay en los demás. Un dispositivo simulador, bajo `~/Library/Developer/CoreSimulator/Devices`, contiene las aplicaciones y los datos que pusiste en él. Eso se parece más a un teléfono que a una caché. LightMac deja un simulador que aún puede arrancar para que elijas tú. Uno que simctl informa como no disponible, cuyo runtime no está instalado, nunca puede arrancar. Ese es seguro tratarlo como cold.

Los propios runtimes son grandes. Elimina uno del que ya no arrancas desde Xcode, o con `simctl`, un runtime cada vez. No arrastres la carpeta CoreSimulator a la Papelera. Enumerar lo instalado solo lee:

```
xcrun simctl runtime list
```

## ¿Puedo eliminar node_modules?

Sí, si el proyecto tiene un lockfile. Una carpeta `node_modules` son las dependencias instaladas de un proyecto. [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/) requiere un `package-lock.json` (o `npm-shrinkwrap.json`), elimina el contenido existente de `node_modules`, e instala exactamente lo que dice el lockfile. No escribirá un lockfile nuevo. Yarn, pnpm y Bun tienen sus propios lockfiles y hacen el mismo trabajo. La espera es la instalación, y necesita la red la primera vez que los paquetes no están ya en caché.

Que no haya lockfile junto al proyecto significa que nada puede devolver ese árbol como estaba. LightMac no ofrece esa carpeta. Un proyecto cuyo lockfile tiene cambios sin confirmar también se deja para ti. La lista de dependencias es su propia pantalla, con su propio botón. La limpieza con un clic solo se lleva las carpetas de un proyecto cuando ningún archivo del proyecto cambió en 90 días y nada lo tiene abierto. Los detalles están en [¿Puedo eliminar node_modules en proyectos viejos?](/es/folders/node-modules/).

La caché de descargas del gestor de paquetes es una carpeta distinta: la caché de npm, la de Yarn, el almacén de pnpm. La siguiente instalación la vuelve a llenar. Eliminar la caché no elimina el `node_modules` del proyecto, y eliminar `node_modules` no vacía la caché. Diez copias de un árbol también pueden compartir bloques de disco, así que un titular que suma sus tamaños no es el espacio que recuperas.

## ¿Cómo libero espacio de Docker sin perder datos?

Las imágenes y la caché de compilación vuelven la próxima vez que descargues o compiles. Los volúmenes no. Contienen bases de datos y otros datos que creaste dentro de Docker. `docker system df` muestra qué es recuperable. `docker system prune` elimina contenedores detenidos, redes sin usar, imágenes colgantes y caché de compilación, y pregunta primero. Deja los volúmenes fuera de ese comando.

El archivo de imagen de disco, `Docker.raw`, no es ninguna de estas cosas. Finder puede mostrar su tamaño máximo en lugar de los bytes que usa, y eliminarlo tira cada imagen y contenedor. Esa distinción está en [Por qué el almacenamiento del Mac sigue lleno después de eliminar archivos](/es/articles/why-mac-storage-numbers-disagree/). Cerrar Docker cuando terminas es la pregunta de velocidad, en [¿Por qué mi Mac va lento?](/es/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## ¿Dónde guarda Ollama los modelos y puedo eliminarlos?

[Ollama guarda los modelos en `~/.ollama/models`](https://docs.ollama.com/faq) en un Mac, salvo que `OLLAMA_MODELS` apunte a otro sitio. `ollama ls` los enumera. `ollama rm` elimina un modelo. Úsalo en lugar de eliminar archivos en la carpeta a mano. Los modelos vuelven con `ollama pull`. Son grandes, y no son registros. LightMac no los pone en la limpieza con un clic.

Hugging Face guarda la caché del hub en `~/.cache/huggingface/hub` por defecto. La carpeta superior, `~/.cache/huggingface`, es `HF_HOME`, y [Hugging Face dice que esa carpeta contiene tu token y la caché.](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables) El archivo de token es `~/.cache/huggingface/token`. Elimina un modelo de la caché del hub, o con `hf cache rm`. Deja el archivo de token donde está.

## La espera, en una tabla

| Qué | ¿Vuelve? | La espera |
| --- | --- | --- |
| DerivedData, proyecto aún en disco | Sí, en la siguiente compilación | Una compilación completa y un índice nuevo |
| DerivedData, proyecto desaparecido | Nada que reconstruir | Ninguna |
| Símbolos de soporte de dispositivos | Sí, la próxima vez que conectes ese dispositivo | La copia que hace Xcode |
| Archives | No | Conserva cualquier compilación que puede que aún tengas que depurar |
| Simulador que aún puede arrancar | Los datos que hay en él son tuyos | Tu decisión |
| Simulador cuyo runtime ha desaparecido | Solo si reinstalas ese runtime | Una descarga de varios gigabytes |
| `node_modules` con un lockfile | Sí | `npm ci`, o el equivalente para Yarn, pnpm o Bun |
| `node_modules` sin lockfile | No | Déjalo |
| Caché de npm, Yarn o pnpm | Sí, en la próxima instalación | Una descarga |
| Imágenes de Docker y caché de compilación | Sí, en el siguiente pull o compilación | La descarga o la compilación |
| Volúmenes de Docker | No | Déjalos |
| Modelos de Ollama o Hugging Face | Sí, una descarga | A menudo larga. El token de Hugging Face se queda |

Cada carpeta tiene su propia página, con la ruta exacta, los comandos y lo que LightMac hace con ella, bajo [Carpetas](/es/folders/).

Si una fila dice que la carpeta no vuelve, no pertenece a una limpieza con un clic. Los archivos que un limpiador debe rechazar aunque estén junto a una caché están en [Qué nunca debe eliminar un limpiador de Mac](/es/articles/what-a-mac-cleaner-must-never-delete/).

## Fuentes

- Apple, [Xcode Tips and Tricks Group Lab](https://developer.apple.com/videos/play/wwdc2026/8013/), sesión 8013 de la WWDC26. El menú Delete Derived Data, y por qué el equipo de Xcode preferiría que no lo necesitaras.
- npm, [npm ci](https://docs.npmjs.com/cli/v12/commands/npm-ci/). Requiere un lockfile, elimina el contenido existente de `node_modules`, no reescribe el lockfile.
- Ollama, [FAQ: where models are stored](https://docs.ollama.com/faq). En macOS, `~/.ollama/models`.
- Hugging Face, [Environment variables](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME` contiene el token y la caché. Por defecto `~/.cache/huggingface`.
- Docker Docs, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Qué elimina `docker system prune`, y qué destruye eliminar la imagen de disco.
