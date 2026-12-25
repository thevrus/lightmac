---
title: "¿Dónde guarda LM Studio los modelos y puedo eliminarlos?"
description: Sí. LM Studio guarda los modelos en ~/.lmstudio/models, una carpeta por editor y modelo. Vuelve a descargarlos con lms get y cambia la carpeta en My Models.
date: 2026-12-18
path: ~/.lmstudio/models
safe: Sí, una vez que aceptas descargarlos de nuevo. Elimina un modelo desde My Models o borra su carpeta.
comesBack: Sí, con lms get o con el descargador de la aplicación. La espera es la descarga.
lightmac: Solo revisión. Los modelos nunca están en la limpieza con un clic. Limpiar en la app se lleva los registros del servidor y las cachés de la aplicación.
measured: Vacía en uno de nuestros Mac en diciembre de 2026 (8 KB)
---

LM Studio guarda los modelos descargados en `~/.lmstudio/models`, y sí, puedes eliminarlos. Cada uno se descarga de nuevo desde la aplicación o con `lms get`. Son grandes, así que el coste real es la espera, y merece la pena revisar la carpeta si te falta espacio.

## ¿Dónde está la carpeta de modelos de LM Studio?

La guía de importación de LM Studio muestra la estructura como `~/.lmstudio/models/`, luego una carpeta de editor, una carpeta de modelo y el archivo del modelo dentro. Su ejemplo es `infra-ai/ocelot-v1/ocelot-v1-instruct-q4_0.gguf`. Esa estructura sigue cómo se nombran los modelos de Hugging Face.

La documentación de LM Studio no indica la ruta por defecto como regla, así que comprueba en la pestaña My Models la carpeta que usa tu copia. La pestaña es también donde se cambia la carpeta. En el Mac que medimos, `~/.lmstudio/models` ocupaba 8 KB y estaba vacía, así que no tenemos ninguna cifra de tamaño.

LightMac busca también en un segundo lugar, `~/.cache/lm-studio/models`. Esa ruta es un detalle de LightMac y no procede de la documentación de LM Studio.

## ¿Cómo enumero los modelos en disco?

```
lms ls
```

La documentación de la CLI de LM Studio lo describe como la lista de los modelos descargados en tu máquina, con tamaño, arquitectura y parámetros. `lms ls --detailed` muestra más por modelo, `--llm` y `--embedding` filtran por tipo, y `--json` es para scripts.

## ¿Cómo descargo un modelo de nuevo?

```
lms get <model>
```

La documentación describe `lms get` como búsqueda y descarga. Añade `@` y una cuantización para elegir una, por ejemplo `llama-3.1-8b@q4_k_m`. `--gguf` y `--mlx` limitan las opciones a un formato. Sin nombre de modelo muestra recomendaciones elegidas por el equipo.

## ¿Cómo elimino un modelo?

Elimínalo en la aplicación o elimina su carpeta bajo el directorio de modelos. No encontramos ningún comando `lms` para eliminar un modelo en la documentación de la CLI de LM Studio, cuya lista de modelos locales cubre chat, get, import, load, ls y ps. Así que no podemos indicarte ninguno.

## ¿Cómo cambio el directorio de modelos?

La guía de descarga de LM Studio dice que cambias el directorio de modelos en la pestaña My Models. Mueve las carpetas de editor existentes al nuevo directorio con la misma estructura, o descárgalas de nuevo. `lms ls` lee la carpeta que definas allí.

## ¿Qué más escribe LM Studio?

| Qué | Dónde | Vuelve |
| --- | --- | --- |
| Modelos | `~/.lmstudio/models` | Descargar de nuevo |
| Registros del servidor | `~/.lmstudio/server-logs` | Se escriben mientras el servidor se ejecuta |
| Cachés de la aplicación | En `~/Library/Caches` | La aplicación las reconstruye |

Los chats son una carpeta distinta, `~/.lmstudio/conversations`, según la documentación de chat de LM Studio. Son tus propios datos y no una caché.

## Qué hace LightMac con LM Studio

Los modelos en `~/.lmstudio/models` y `~/.cache/lm-studio/models` están en revisión. LightMac los muestra y espera, porque cada uno es una descarga grande. Los registros del servidor en `~/.lmstudio/server-logs` son basura y van en la limpieza con un clic, y Limpiar en la app se lleva las cachés de la aplicación, también las usadas hace poco. La orden `clm` espera a que lleven 3 días sin uso. Todo lo que LightMac elimina va a la Papelera, y Deshacer lo devuelve. La lista completa está en [Qué limpia LightMac](/es/safety/).

Un modelo que también descargaste en otro sitio ocupa espacio dos veces: consulta [modelos de Ollama](/es/folders/ollama-models/) y la [caché de Hugging Face](/es/folders/huggingface-cache/). La espera de cada carpeta de desarrollador está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- LM Studio, [Import models](https://lmstudio.ai/docs/app/advanced/import-model). La estructura `~/.lmstudio/models/`.
- LM Studio, [Download an LLM](https://lmstudio.ai/docs/app/basics/download-model). Cambiar el directorio de modelos en My Models.
- LM Studio, [lms get](https://lmstudio.ai/docs/cli/local-models/get) y [lms ls](https://lmstudio.ai/docs/cli/local-models/ls). Opciones y uso.
- LM Studio, [CLI](https://lmstudio.ai/docs/cli). La lista de comandos `lms`.
- LM Studio, [Chat](https://lmstudio.ai/docs/app/basics/chat). La carpeta de conversaciones.
