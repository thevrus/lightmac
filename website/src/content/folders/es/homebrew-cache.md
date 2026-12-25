---
title: "¿Puedo eliminar la caché de Homebrew? brew cleanup y dónde se encuentra"
description: Sí. ~/Library/Caches/Homebrew solo contiene descargas. Ejecuta brew cleanup, añade --prune=all para vaciarla y usa -n primero para ver qué se iría.
date: 2026-12-18
path: ~/Library/Caches/Homebrew
safe: Sí. Contiene bottles, casks y metadatos descargados. El software instalado vive en otro lugar.
comesBack: Una descarga, la próxima vez que reinstales o actualices un paquete cuyo archivo se eliminó.
lightmac: Limpiar en la app se lleva las descargas de Homebrew (downloads y Cask), también las usadas hace poco.
measured: 2.7 GB en ~/Library/Caches/Homebrew, de los cuales downloads eran 2.3 GB, en uno de nuestros Mac en diciembre de 2026
---

Sí, puedes eliminar la caché de Homebrew. `~/Library/Caches/Homebrew` contiene los archivos que Homebrew descargó, así que eliminarlos cuesta una descarga si más adelante reinstalas ese paquete. Tus formulae y casks instalados están en el prefijo de Homebrew, no en esta carpeta. La forma más segura de vaciarla es el propio `brew cleanup` de Homebrew.

## ¿Dónde está la caché de Homebrew?

Pregunta a Homebrew:

```
brew --cache
```

En macOS el valor por defecto es `~/Library/Caches/Homebrew`. El [manpage de Homebrew](https://docs.brew.sh/Manpage) dice que `$HOMEBREW_CACHE` la establece ("Use this directory as the download cache"), así que una respuesta distinta significa que esa variable está definida. En uno de nuestros Mac la carpeta ocupaba 2.7 GB, y 2.3 GB de eso estaba en `downloads`.

## ¿Qué elimina brew cleanup?

Según `brew help cleanup`, elimina archivos de bloqueo obsoletos y descargas caducadas de todas las formulae y casks, y versiones viejas de las formulae instaladas. Con nombres detrás, hace esto solo para esos paquetes. También elimina las descargas de más de 120 días. Puedes cambiar ese límite con `$HOMEBREW_CLEANUP_MAX_AGE_DAYS`.

El `brew cleanup` simple es conservador a propósito. Una descarga reciente, o de la versión que tienes instalada, puede quedarse.

## ¿Cómo libero el máximo espacio?

Usa las opciones, en este orden:

| Comando | Qué hace |
| --- | --- |
| `brew cleanup -n` | Simulación. Muestra qué se eliminaría, no elimina nada. |
| `brew cleanup` | La limpieza estándar descrita arriba. |
| `brew cleanup --prune=all` | Elimina todos los archivos de caché. `--prune=<days>` elimina los de más de ese número de días. |
| `brew cleanup -s` | Limpia la caché a fondo, incluidas las descargas de las versiones más recientes. Las descargas de formulae y casks instalados se conservan. |
| `brew cleanup --prune-prefix` | Solo poda enlaces simbólicos y directorios del prefijo y no elimina ningún otro archivo. |

Ejecuta primero `brew cleanup -n`. La `-n` es la abreviatura de `--dry-run`, y es el único comando de aquí que no puede costarte nada.

Si quieres que la carpeta desaparezca por completo, el mismo texto de ayuda da `rm -rf "$(brew --cache)"`. Eso se salta la Papelera, y los comandos simples de arriba hacen el trabajo con menos riesgo.

## ¿Homebrew se limpia solo?

En parte. Después de `brew install`, `brew upgrade` y `brew reinstall`, Homebrew ejecuta la limpieza de los paquetes que tocó, salvo que `$HOMEBREW_NO_INSTALL_CLEANUP` esté definida. Una limpieza completa también se ejecuta tras el número de días de `$HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, que por defecto es 30. Como esas ejecuciones están ligadas a instalaciones y actualizaciones, un Mac en el que rara vez usas `brew` conserva descargas viejas durante mucho tiempo. Así es como una caché llega a unos pocos gigabytes.

## ¿Qué pasa si la elimino y reinstalo?

No se rompe nada. Homebrew descarga de nuevo el archivo bottle o cask. Pagas el tiempo de descarga.

## Qué hace LightMac con la caché de Homebrew

LightMac trata `~/Library/Caches/Homebrew/downloads` y la carpeta `Cask` como descargas que se pueden volver a obtener, y Limpiar en la app se las lleva, también las usadas hace poco. La orden `clm` espera a que lleven 3 días sin uso. Todo lo que elimina va a la Papelera, y Deshacer lo devuelve. Limpiar nunca ejecuta `brew install`, `uninstall` ni `upgrade`. Lo que puede limpiar está en [Qué limpia LightMac](/es/safety/).

Las demás cachés de paquetes tienen sus propias páginas: [npm, pnpm y Yarn](/es/folders/npm-pnpm-yarn-caches/) y [Gradle, Cargo y Maven](/es/folders/gradle-cargo-maven-caches/). La espera de cada una está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Homebrew, [Manpage](https://docs.brew.sh/Manpage). Opciones de `brew cleanup`, `brew --cache`, `HOMEBREW_CACHE`, `HOMEBREW_CLEANUP_MAX_AGE_DAYS`, `HOMEBREW_CLEANUP_PERIODIC_FULL_DAYS`, `HOMEBREW_NO_INSTALL_CLEANUP`.
- Comprobado localmente: `brew help cleanup`, `brew --cache`, `du -sh`.
