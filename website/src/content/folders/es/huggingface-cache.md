---
title: "¿Puedo eliminar la caché de Hugging Face? Dónde viven los modelos y los tokens"
description: Sí. ~/.cache/huggingface/hub contiene modelos y conjuntos de datos que se pueden volver a descargar. Usa hf cache rm para eliminarlos y deja en paz el archivo de token en la carpeta superior.
date: 2026-12-18
path: ~/.cache/huggingface
safe: Sí para hub, datasets y xet, que se descargan de nuevo en el siguiente uso. No para el archivo de token junto a ellos.
comesBack: Sí. La próxima vez que una biblioteca pida un modelo o conjunto de datos, lo descarga de nuevo.
lightmac: Solo revisión. hub, datasets y xet se enumeran, nunca en la limpieza con un clic, y el archivo de token nunca está en la lista.
measured: Vacía en uno de nuestros Mac en diciembre de 2026 (0 bytes)
---

Sí, puedes eliminar lo que hay en la caché de Hugging Face. `~/.cache/huggingface/hub` contiene modelos y conjuntos de datos que se descargan de nuevo la próxima vez que algo los pide. El único archivo que hay que conservar es el token, que está en la carpeta superior.

## ¿Dónde guarda Hugging Face los modelos en un Mac?

Por defecto en `~/.cache/huggingface/hub`. La documentación de Hugging Face llama `HF_HOME` a la carpeta superior, y dice que contiene tu token y la caché. Si `XDG_CACHE_HOME` está definida y `HF_HOME` no, el hogar pasa a ser `$XDG_CACHE_HOME/huggingface`.

| Carpeta o archivo | Variable | Qué contiene |
| --- | --- | --- |
| `~/.cache/huggingface` | `HF_HOME` | El padre de todo lo siguiente |
| `hub` | `HF_HUB_CACHE` | Modelos, conjuntos de datos y spaces del Hub |
| `datasets` | `HF_DATASETS_CACHE` | Conjuntos de datos cargados por la biblioteca `datasets` |
| `xet` | `HF_XET_CACHE` | Fragmentos de subida y datos de staging de la capa de almacenamiento Xet |
| `assets` | `HF_ASSETS_CACHE` | Archivos que otras bibliotecas guardan en caché, como datos preprocesados |
| `token` | `HF_TOKEN_PATH` | Tu token de acceso |

La caché en el Mac que medimos estaba vacía, así que no hay ninguna cifra de tamaño para ella. Los modelos suelen ocupar varios GB cada uno, por eso merece la pena echar un vistazo a esta carpeta en un Mac que haya ejecutado `transformers` o `diffusers`.

## ¿Cómo veo qué hay en la caché?

```
hf cache ls
```

Por defecto agrupa por repositorio e imprime el tamaño, la hora del último acceso y la de la última modificación. Añade `--revisions` para enumerar cada snapshot. Los filtros admiten tamaños y edades, como `--filter "size>1GB"` y `--filter "accessed>30d"`. `--sort size:desc` pone primero los más grandes.

## ¿Cómo elimino parte de forma segura?

Usa `hf cache rm`. Acepta un repo como `model/bert-base-cased` o un hash de revisión, pregunta antes de eliminar y tiene una vista previa:

```
hf cache rm model/bert-base-cased --dry-run
hf cache rm model/bert-base-cased
```

Elimina permanentemente, así que no hay paso por la Papelera. Para vaciar todo lo no usado en un año, la documentación lo combina con `ls`:

```
hf cache rm $(hf cache ls --filter "accessed>1y" -q) -y
```

Para eliminar un archivo, como una sola cuantización GGUF, pasa una URI de archivo `hf://`. Hugging Face dice que el archivo se descarga de nuevo cuando se necesita la próxima vez.

`hf cache prune` elimina las revisiones a las que no apunta ninguna rama ni etiqueta, los archivos `.incomplete` sobrantes de descargas interrumpidas y los blobs compartidos que ningún repo en caché usa. También acepta `--dry-run`.

## ¿Por qué la carpeta de caché está llena de enlaces simbólicos?

Dentro de cada carpeta de repo, `snapshots` contiene enlaces simbólicos que apuntan a archivos en `blobs`. Un archivo que es igual en dos revisiones se guarda una sola vez. Por eso eliminar a mano una carpeta de snapshot puede dejar atrás los blobs, y por eso `hf cache rm` es mejor opción. Elimina los blobs solo cuando ninguna otra revisión en caché los usa. Hugging Face también escribe un archivo `CACHEDIR.TAG` para que las herramientas de copia de seguridad sepan que la carpeta se puede volver a descargar.

## ¿Puedo eliminar la carpeta xet?

Sí. La guía de Hugging Face dice que, para recuperar el espacio que usa Xet o para depurar un problema de caché, puedes eliminar por completo el directorio `xet`. Contiene fragmentos y datos de staging para subidas, y los archivos descargados se quedan en `hub`. Si una subida se interrumpió, puede que tenga que empezar de nuevo.

## ¿Puedo eliminar el archivo de token?

Puedes, pero entonces habrás cerrado sesión y los modelos con acceso restringido o privados no se descargarán hasta que vuelvas a iniciar sesión. LightMac nunca lo enumera. El archivo es `~/.cache/huggingface/token`, o donde apunte `HF_TOKEN_PATH`. Si `HF_TOKEN` está definida en tu entorno, ese valor tiene precedencia sobre el archivo.

## Qué hace LightMac con la caché de Hugging Face

`~/.cache/huggingface/hub`, `datasets` y `xet` están en revisión. Se muestran con sus tamaños y esperan a que elijas, dado que un modelo grande es una descarga lenta. No forman parte de la limpieza con un clic. El archivo de token nunca está en la lista. Todo lo que LightMac elimina va a la Papelera, y Deshacer lo devuelve. La lista completa está en [Qué limpia LightMac](/es/safety/).

Si ejecutas modelos localmente probablemente tienes más de un almacén: [Ollama](/es/folders/ollama-models/) y [LM Studio](/es/folders/lm-studio-models/) guardan cada uno su propia copia de un modelo que también descargaste aquí. La espera de cada uno está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Hugging Face, [Understand caching](https://huggingface.co/docs/huggingface_hub/guides/manage-cache). Ubicación por defecto, estructura de carpetas, `hf cache ls`, `rm`, `prune`, el directorio `xet`, `CACHEDIR.TAG`.
- Hugging Face, [Environment variables](https://huggingface.co/docs/huggingface_hub/package_reference/environment_variables). `HF_HOME`, `HF_HUB_CACHE`, `HF_XET_CACHE`, `HF_ASSETS_CACHE`, `HF_TOKEN`, `HF_TOKEN_PATH`, `XDG_CACHE_HOME`.
