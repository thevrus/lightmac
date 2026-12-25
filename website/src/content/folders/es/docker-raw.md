---
title: "¿Puedo eliminar Docker.raw? Por qué parece enorme y no se reduce"
description: No. Docker.raw es toda la imagen de disco de Docker Desktop, así que eliminarla pierde cada imagen, contenedor y volumen. Finder muestra su tamaño máximo, no lo que usa.
date: 2026-12-18
path: ~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw
safe: No. Contiene cada imagen, contenedor y volumen de Docker Desktop. Haz la limpieza desde dentro de Docker.
comesBack: Las imágenes y la caché de compilación vuelven con un pull o una compilación. Los volúmenes y todo lo que creaste dentro de los contenedores no.
lightmac: Solo revisión, y no forma parte de Limpiar. LightMac nunca elimina Docker.raw ni los volúmenes. Puede ejecutar dos comandos de limpieza acotados por ti.
---

No, no elimines Docker.raw. En un Mac, Docker Desktop guarda sus contenedores Linux y sus imágenes en un único archivo de imagen de disco grande, y ese archivo es todo el almacenamiento de Docker. Si lo eliminas, se va con él cada imagen, contenedor y volumen. Si quieres el espacio, haz la limpieza desde dentro de Docker y lee primero el tamaño real del archivo.

## ¿Dónde está Docker.raw en un Mac?

La FAQ de Docker para Mac da `~/Library/Containers/com.docker.docker/Data/vms/0/data` como la carpeta, con `Docker.raw` dentro. La ubicación actual se muestra en Settings, en VM resources, y puedes cambiarla allí con Disk image location y Apply. Docker advierte que no muevas el archivo en Finder, porque Docker Desktop puede perder su rastro.

La ruta puede diferir en tu Mac si se cambió la ubicación de la imagen de disco, así que comprueba Settings antes de buscar en Finder. El Mac que medimos no tiene Docker instalado, así que esta página no tiene ninguna medición de tamaño propia.

## ¿Por qué Finder muestra un Docker.raw enorme?

Finder, y muchas otras herramientas, informan el tamaño máximo del archivo, no el espacio que usa. La imagen de disco crece a medida que la usas. El ejemplo propio de Docker es un archivo que usa unos 2.3 GB en disco frente a un máximo de 64 GB. Un Docker.raw que Finder llama 64 GB puede estar ocupando una fracción pequeña de eso.

Para ver la cifra real, ejecuta esto en la carpeta de datos:

```
ls -klsh Docker.raw
```

El primer número son los bloques realmente usados. Para lo que hay dentro de la imagen, usa `docker system df -v`.

## ¿Por qué el archivo no se reduce después de hacer la limpieza?

La limpieza libera espacio dentro del disco Linux, y Docker tiene entonces que devolver ese espacio al Mac. La FAQ de Docker dice que eliminar imágenes libera espacio, pero el espacio no se libera automáticamente cuando se eliminan archivos dentro de contenedores en ejecución, y que el host puede tardar unos minutos en mostrar el cambio.

Para pedir a Docker que devuelva el espacio, la FAQ da este comando:

```
docker run --privileged --pid=host docker/desktop-reclaim-space
```

Comprueba el resultado con `ls -klsh Docker.raw` y no con la cifra de tamaño máximo de Finder.

## ¿Qué elimina docker system prune?

Por defecto elimina contenedores detenidos, redes que no usa ningún contenedor, imágenes colgantes y caché de compilación sin usar. Pide confirmación antes. Los volúmenes se conservan salvo que añadas una opción.

| Comando | Qué elimina |
| --- | --- |
| `docker system df` | Nada. Muestra el espacio usado por imágenes, contenedores, volúmenes y caché de compilación |
| `docker image prune` | Solo imágenes colgantes. `-a` añade cada imagen que ningún contenedor usa |
| `docker builder prune` | Caché de compilación. `--filter until=168h` la limita a la caché de más de una semana |
| `docker system prune` | Contenedores detenidos, redes sin usar, imágenes colgantes, caché de compilación |
| `docker system prune --volumes` | Lo anterior, más los volúmenes anónimos que ningún contenedor usa |

En los volúmenes viven bases de datos y otros datos, así que déjalos fuera salvo que sepas qué contiene cada uno. Enuméralos primero con `docker volume ls`. Docker los deja fuera de la limpieza por defecto para que no se eliminen datos importantes por accidente.

## ¿Cómo hago Docker.raw más pequeño para siempre?

Reducir el tamaño de la imagen de disco en Settings, en VM resources, establece un nuevo máximo. La FAQ de Docker es clara sobre el coste: reducir el máximo elimina la imagen de disco actual, y se pierden todos los contenedores y las imágenes. Haz antes una copia de seguridad de lo que necesites y exporta los datos de los volúmenes que te importen.

Así que el orden es: ejecuta `docker system df`, limpia lo recuperable, ejecuta el comando de reclamación y luego comprueba el tamaño real. Redimensiona solo si aceptas empezar Docker desde cero.

## Qué hace LightMac con Docker

Docker está en revisión, y nada de ello forma parte de la limpieza con un clic. La pantalla Developer > Docker de LightMac muestra lo que liberaría la propia limpieza de Docker, leído de `docker system df`. Un botón ejecuta exactamente `docker builder prune -f --filter until=168h` y `docker image prune -f`, y nada más. Lo pide antes, porque esa limpieza es propia de Docker y permanente: sin Papelera, sin Deshacer. Nunca elimina Docker.raw ni los volúmenes.

Las imágenes de disco de OrbStack, Colima, Lima, Tart, minikube y Podman están protegidas y nunca se eliminan. Limpiar en la app se lleva la caché local de Buildx en `~/.docker/buildx/cache`, aunque se haya usado hace poco. La orden `clm` espera a que lleve 3 días sin uso. Los modelos de Docker Model Runner en `~/.docker/models` esperan en revisión, dado que `docker model pull` los vuelve a descargar. Los archivos que LightMac elimina por sí mismo van a la Papelera, y Deshacer los devuelve. La lista completa está en [Qué limpia LightMac](/es/safety/).

Los datos de Docker son solo uno de los grandes almacenes. Los [modelos de Ollama](/es/folders/ollama-models/) y las [descargas de Hugging Face](/es/folders/huggingface-cache/) también solo vuelven descargándolas de nuevo, y la [caché de Homebrew](/es/folders/homebrew-cache/) es la barata. La espera de cada uno está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Docker, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). Ruta de la imagen de disco, tamaño máximo frente a tamaño real, comando de reclamación, redimensionado.
- Docker, [docker system prune](https://docs.docker.com/reference/cli/docker/system/prune/). Qué elimina, y `--volumes`.
- Docker, [Prune unused Docker objects](https://docs.docker.com/engine/manage-resources/pruning/). Limpieza de imágenes, contenedores, volúmenes y caché de compilación, y filtros `until`.
- Docker, [docker system df](https://docs.docker.com/reference/cli/docker/system/df/). `-v` para el detalle.
- Docker, [Docker Desktop settings](https://docs.docker.com/desktop/settings-and-maintenance/settings/). Ubicación de la imagen de disco y límite de uso de disco.
