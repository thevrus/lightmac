---
title: "¿Puedo eliminar la caché de npm, pnpm y Yarn? Rutas y comandos"
description: Sí. Las cachés de npm, pnpm y Yarn solo contienen descargas, así que la próxima instalación las vuelve a descargar. Aquí están las rutas, los comandos correctos y por qué _npx es distinto.
date: 2026-12-18
path: ~/.npm/_cacache, ~/Library/pnpm/store, ~/Library/Caches/Yarn
safe: Sí para las cachés de descarga. La próxima instalación vuelve a descargar. ~/.npm/_npx es distinto, porque npx ejecuta herramientas desde ahí.
comesBack: Una descarga en la próxima instalación, así que necesitas la red una vez por cada paquete que uses.
lightmac: Limpiar en la app se lleva las cachés de descarga de npm, pnpm y Yarn, también las usadas hace poco. Las herramientas npx y la caché global de Yarn Berry esperan.
measured: 65 MB en ~/.npm/_cacache, y 13 GB en el almacén de pnpm (v3 5.3 GB, v10 148 MB, v11 7.7 GB), en uno de nuestros Mac en diciembre de 2026
---

Sí, puedes eliminar las cachés de npm, pnpm y Yarn. Contienen paquetes que el gestor descargó, así que el peor resultado es una descarga en tu próxima instalación. Tus proyectos, sus carpetas `node_modules` y sus lockfiles no están en ellas. La única carpeta en la misma zona que no es una caché simple es `~/.npm/_npx`, tratada más abajo.

## ¿Dónde guarda cada gestor de paquetes su caché?

| Gestor | Ruta por defecto en macOS | Pregunta a la herramienta |
| --- | --- | --- |
| npm | `~/.npm/_cacache` | `npm config get cache` |
| pnpm | `~/Library/pnpm/store` | `pnpm store path` |
| Yarn classic | `~/Library/Caches/Yarn` | `yarn cache dir` |

La [documentación](https://docs.npmjs.com/cli/v11/commands/npm-cache) de npm sitúa la caché en `~/.npm` en sistemas POSIX, con los datos en una carpeta llamada `_cacache`. El [ajuste de almacén](https://pnpm.io/settings/store) de pnpm usa por defecto `~/Library/pnpm/store` en macOS, salvo que `$PNPM_HOME` o `$XDG_DATA_HOME` esté definida. Si tu ruta difiere, esas variables o un ajuste `storeDir` son la razón. Pregunta a la herramienta, como en la tabla, en lugar de suponer.

## ¿Cómo vacío la caché de npm?

Ejecuta `npm cache clean --force`. La documentación de npm llama a vaciarla "typically unnecessary", porque la caché se autorrepara y los datos dañados se eliminan y se vuelven a descargar. La opción `--force` es necesaria porque la caché solo debe vaciarse para recuperar espacio en disco.

Para comprobarla en su lugar, ejecuta `npm cache verify`. Funciona sin conexión, elimina datos que ya no se necesitan y comprueba la integridad de lo que queda. En uno de nuestros Mac `~/.npm/_cacache` contenía 65 MB, así que para mucha gente esta es la pequeña.

## ¿Cómo vacío el almacén de pnpm?

Ejecuta `pnpm store prune`. Elimina paquetes que ningún proyecto del sistema usa. La [documentación del almacén](https://pnpm.io/cli/store) de pnpm dice que la poda no tiene efectos secundarios en tus proyectos, y un paquete que eliminó se descarga de nuevo cuando se necesita. También dice que pnpm conserva versiones viejas tras una actualización, así que los paquetes sin uso se acumulan hasta que podas.

pnpm ahorra disco [enlazando con enlaces duros](https://pnpm.io/symlinked-node-modules-structure) cada archivo de `node_modules` a una única copia en el almacén. Eso tiene dos consecuencias. El `node_modules` de un proyecto ocupa poco espacio extra por sí solo. Y un paquete que cualquier proyecto sigue enlazando no está sin uso, así que la poda lo deja.

En uno de nuestros Mac el almacén ocupaba 13 GB, en tres carpetas nombradas por la versión del almacén: v3 con 5.3 GB, v10 con 148 MB y v11 con 7.7 GB. `pnpm store path` imprime la que usa ahora tu pnpm. No encontramos ninguna documentación de pnpm que explique las carpetas de versiones viejas, así que trata las otras dos como restos a comprobar, no como algo probadamente seguro para la poda. Son datos de descarga como el resto, pero la forma de estar seguro es `pnpm store path`, y luego mirar qué más hay junto a él.

## ¿Cómo vacío la caché de Yarn?

En Yarn classic, `yarn cache clean` [vacía la caché global](https://classic.yarnpkg.com/en/docs/cli/cache), y el siguiente `yarn install` la vuelve a llenar. `yarn cache dir` imprime dónde está y `yarn cache list` enumera los paquetes que contiene. También puedes dar nombres de módulos para limpiar solo esos.

En Yarn Berry el comando se comporta de forma distinta. [`yarn cache clean`](https://yarnpkg.com/cli/cache/clean) elimina por defecto la caché por proyecto, `--mirror` elimina en su lugar el espejo global, y `--all` elimina ambos. Con el valor por defecto `enableGlobalCache: true`, Yarn guarda [los archivos de caché en su carpeta global](https://yarnpkg.com/configuration/yarnrc) en lugar del proyecto, y `globalFolder` define dónde está esa carpeta. Ejecuta `yarn install` después de limpiarla.

## ¿Por qué ~/.npm/_npx es distinto?

No es una caché de descargas en el mismo sentido. `npx` instala una herramienta ahí y la ejecuta desde esa carpeta. Los servidores MCP que arrancan con `npx` son un ejemplo. Si eliminas la carpeta mientras uno se está ejecutando, esa herramienta pierde sus módulos. npm tiene sus propios comandos para ello: `npm cache npx ls` enumera las entradas, `npm cache npx rm` elimina algunas o todas, y `npm cache npx info` muestra una. Cierra primero las herramientas que la usan.

## Qué hace LightMac con estas cachés

La caché de npm (`~/.npm/_cacache` y `_prebuilds`), el almacén de pnpm y su caché de metadatos, las instalaciones `dlx` de pnpm y la caché de Yarn classic son cachés de descarga que Limpiar en la app se lleva, también las usadas hace poco. La orden `clm` espera a que lleven 3 días sin uso. `~/.npm/_npx` y la caché global de Yarn Berry (`~/.yarn/berry/cache`) están marcadas como revisión, así que esperan. Todo lo que LightMac elimina va a la Papelera, y Deshacer lo devuelve. La lista está en [Qué limpia LightMac](/es/safety/).

Relacionado: las carpetas de proyecto que alimentan estas cachés están en [la página de node_modules](/es/folders/node-modules/), y las demás cachés de paquetes están en [la caché de Homebrew](/es/folders/homebrew-cache/) y en [Gradle, Cargo y Maven](/es/folders/gradle-cargo-maven-caches/). La espera de cada una está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- npm, [npm cache](https://docs.npmjs.com/cli/v11/commands/npm-cache). Ubicación, `clean --force`, `verify`, subcomandos `npx`, autorreparación.
- pnpm, [pnpm store](https://pnpm.io/cli/store) y [store settings](https://pnpm.io/settings/store). `store path`, `store prune`, `storeDir` por defecto.
- pnpm, [Symlinked node_modules structure](https://pnpm.io/symlinked-node-modules-structure). Enlaces duros al almacén.
- Yarn classic, [yarn cache](https://classic.yarnpkg.com/en/docs/cli/cache). `dir`, `list`, `clean`.
- Yarn, [yarn cache clean](https://yarnpkg.com/cli/cache/clean) y [.yarnrc.yml](https://yarnpkg.com/configuration/yarnrc). `--mirror`, `--all`, `enableGlobalCache`, `globalFolder`.
- Comprobado localmente: `npm cache --help`, `du -sh`.
