---
title: "¿Dónde guarda Ollama los modelos en un Mac y puedo eliminarlos?"
description: Ollama guarda los modelos en ~/.ollama/models. Elimina uno con ollama rm y vuelve a descargarlo más tarde. No elimines archivos a mano, y OLLAMA_MODELS mueve la carpeta.
date: 2026-12-18
path: ~/.ollama/models
safe: Sí, una vez que aceptas descargarlos de nuevo. Usa ollama rm, no Finder, para que los propios registros de Ollama sigan siendo correctos.
comesBack: Sí, con ollama pull. La espera es la descarga, y los modelos son grandes.
lightmac: Solo revisión. Los modelos nunca están en la limpieza con un clic. Limpiar en la app se lleva los registros de Ollama y sus cachés de aplicación.
measured: 46 GB en ~/.ollama/models en uno de nuestros Mac, tres modelos de 7.7 GB, 18 GB y 23 GB (diciembre de 2026)
---

Ollama guarda los modelos en `~/.ollama/models` en un Mac. Puedes eliminar cualquiera de ellos, porque `ollama pull` descarga uno de nuevo. Usa `ollama rm` para ello, para que la propia lista de Ollama siga en sintonía con el disco.

## ¿Dónde guarda Ollama sus modelos?

La FAQ de Ollama da `~/.ollama/models` en macOS. En uno de nuestros Mac esa carpeta contenía 46 GB de tres modelos, de 7.7 GB, 18 GB y 23 GB, y `ollama list` mostraba que todos se modificaron por última vez dos meses antes. Dentro vimos carpetas `blobs` y `manifests`. Los blobs son archivos nombrados por hash, así que no puedes saber desde Finder qué modelo posee cada archivo.

## ¿Cómo veo y elimino modelos?

```
ollama list
ollama rm MODEL
```

`ollama list` muestra cada modelo con su tamaño y cuándo se modificó. El texto de ayuda de `ollama rm` dice "Remove a model" y acepta uno o más nombres de modelo, así que `ollama rm gemma4` es la forma que usa la documentación de la CLI de Ollama.

Para recuperar uno:

```
ollama pull MODEL
```

## ¿Puedo eliminar archivos en la carpeta blobs a mano?

No. Los nombres de los blobs son hashes, y tus manifiestos apuntan a ellos. Un archivo que elimines a mano puede dejar un modelo que aún aparece en `ollama list` y no se ejecuta. `ollama rm` elimina un modelo a través de Ollama, que sabe lo que posee. No pudimos encontrar documentación de Ollama sobre cómo se comparten los blobs entre modelos, así que dejamos fuera ese detalle y decimos solo esto: usa el comando.

## ¿Cómo muevo los modelos a otra unidad?

Define `OLLAMA_MODELS` con la carpeta que quieres. La FAQ de Ollama dice que si ejecutas Ollama como aplicación de macOS, defines las variables de entorno con `launchctl` y luego reinicias la aplicación:

```
launchctl setenv OLLAMA_MODELS "/path/to/models"
```

Copia o vuelve a descargar los modelos en la nueva carpeta, porque la nueva ubicación empieza vacía. Tras un traslado, el viejo `~/.ollama/models` es la carpeta a vaciar.

## ¿Merece la pena eliminar modelos que rara vez uso?

Normalmente, sí, si te falta espacio. Tres modelos ocuparon 46 GB en ese Mac, y cada uno está a una descarga de tamaño conocido. Un modelo que abriste la semana pasada no es el que hay que eliminar. Un modelo de hace dos meses que no has ejecutado desde entonces, sí.

| Qué | Dónde | Vuelve |
| --- | --- | --- |
| Modelos | `~/.ollama/models` | `ollama pull MODEL`, una descarga completa |
| Registros | `~/.ollama/logs` | Se escriben de nuevo mientras Ollama se ejecuta |
| Cachés de la aplicación | `~/Library/Caches/com.electron.ollama`, `~/Library/Caches/ollama` | La aplicación las reconstruye |

## Qué hace LightMac con Ollama

Los modelos están en revisión. Son grandes y no son una caché, así que LightMac los muestra y espera a que elijas. Los registros de Ollama en `~/.ollama/logs` son basura y van en la limpieza con un clic. Limpiar en la app se lleva las cachés de la aplicación en `~/Library/Caches/com.electron.ollama` y `~/Library/Caches/ollama`, también las usadas hace poco. La orden `clm` espera a que lleven 3 días sin uso. Todo lo que LightMac elimina va a la Papelera, y Deshacer lo devuelve. La lista completa está en [Qué limpia LightMac](/es/safety/).

Otras carpetas de modelos locales funcionan igual: [modelos de LM Studio](/es/folders/lm-studio-models/) y la [caché de Hugging Face](/es/folders/huggingface-cache/) esperan ambas. Si también usas el ejecutor de modelos de Docker, consulta [Docker.raw](/es/folders/docker-raw/). La espera de cada carpeta de desarrollador está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Ollama, [FAQ](https://docs.ollama.com/faq). Ubicación de los modelos en macOS, `OLLAMA_MODELS`, y definir variables con `launchctl` para la aplicación Mac.
- Ollama, [CLI reference](https://docs.ollama.com/cli). `ollama pull`, `ollama rm`, `ollama ls`.
- `ollama --help` y `ollama rm --help`, ejecutados localmente. Lista de comandos y la línea de uso de `rm`.
