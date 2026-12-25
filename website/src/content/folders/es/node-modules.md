---
title: "¿Puedo eliminar node_modules en proyectos viejos? Primero, comprobar el lockfile"
description: Sí, si el proyecto tiene un lockfile. npm ci o tu gestor de paquetes instala el mismo árbol de nuevo. Sin un lockfile, nada puede restaurarlo exactamente.
date: 2026-12-18
path: <project>/node_modules
safe: Sí cuando hay un lockfile junto a él. Sin un lockfile no se pueden restaurar las mismas versiones, así que déjalo.
comesBack: En la próxima instalación, desde el lockfile. Necesita la red salvo que la caché del gestor de paquetes tenga los paquetes.
lightmac: Enumerado en su propia pantalla. La limpieza con un clic solo lo lleva cuando ningún archivo del proyecto cambió en 90 días, nada tiene el proyecto abierto y un lockfile puede recrearlo.
---

Sí, puedes eliminar `node_modules` en un proyecto que no has tocado desde hace un tiempo, siempre que haya un lockfile junto a él. La carpeta contiene las dependencias instaladas de un proyecto. El lockfile registra exactamente qué versiones eran. Con `package.json` y el lockfile, una instalación reconstruye el mismo árbol. Sin el lockfile, no puede.

## ¿Es seguro eliminar node_modules?

Es seguro cuando el proyecto tiene `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml` o `yarn.lock`. Tu código fuente no está en `node_modules`. Comprueba antes tres cosas:

1. El lockfile existe y está en la carpeta del proyecto, no solo en una carpeta padre.
2. No editaste archivos dentro de `node_modules`. Un parche hecho a mano ahí se pierde.
3. El lockfile no tiene cambios sin confirmar. Si los tiene, la próxima instalación puede no coincidir con el árbol que eliminas.

## ¿Cómo recupero node_modules?

Con npm, ejecuta `npm ci`. Su [documentación](https://docs.npmjs.com/cli/v11/commands/npm-ci) dice que necesita un `package-lock.json` o `npm-shrinkwrap.json` existente, elimina un `node_modules` que ya esté ahí y sale con un error si el lockfile y `package.json` no coinciden, en lugar de reescribir el lockfile. pnpm y Yarn leen sus propios lockfiles e instalan desde ellos de la misma manera.

Los paquetes vienen de la caché de descargas del gestor cuando están en ella, y de la red cuando no. Si también vaciaste esa caché, la primera instalación es una descarga completa. Ambas carpetas están en [la página de cachés de npm, pnpm y Yarn](/es/folders/npm-pnpm-yarn-caches/).

## ¿Cómo encuentro las carpetas node_modules en mi Mac?

Este comando solo lee. Enumera cada carpeta `node_modules` bajo un directorio sin entrar dentro de ellas:

```
find ~/Developer -name node_modules -type d -prune
```

Sustituye `~/Developer` por donde viven tus proyectos. Para ver los tamaños, pasa la lista a `du`:

```
find ~/Developer -name node_modules -type d -prune -exec du -sh {} +
```

Escanear así toda tu carpeta personal es lento. Empieza por la carpeta donde guardas el código.

## ¿Por qué muchas carpetas node_modules suman menos que sus tamaños?

Con pnpm, los archivos en `node_modules` son enlaces duros a una única copia en el almacén. La [documentación](https://pnpm.io/symlinked-node-modules-structure) de pnpm dice que cada archivo de cada paquete dentro de `node_modules` es un enlace duro al almacén direccionable por contenido, y los enlaces simbólicos solo construyen el grafo de dependencias. Dos proyectos con el mismo paquete comparten los bloques de disco. Así que eliminar el `node_modules` de un proyecto pnpm libera poco, y las cifras de una lista pueden sumar más de lo que recuperas.

npm y Yarn classic copian los archivos, así que la carpeta de cada proyecto ocupa su propio espacio. Por eso los proyectos npm viejos son los grandes.

| Caso | ¿Eliminarlo? | Qué vuelve |
| --- | --- | --- |
| Lockfile, sin ediciones locales | Sí | Las mismas versiones, en la próxima instalación |
| Sin lockfile | Déjalo | Una nueva instalación puede elegir versiones más recientes |
| Lockfile con cambios sin confirmar | Mira primero | Lo que diga el lockfile editado |
| Proyecto pnpm | Libera poco | Enlaces al almacén, de vuelta en segundos |

## Qué hace LightMac con node_modules

LightMac enumera las carpetas de dependencias en su propia pantalla, con su propio botón. La limpieza con un clic solo se lleva las carpetas de un proyecto cuando se cumple todo esto: ningún archivo del proyecto cambió en 90 días, nada tiene el proyecto abierto (un editor, una terminal, un `node` en ejecución), un lockfile puede recrearlas y nada tuyo hay dentro. Un proyecto sin lockfile nunca se ofrece, y uno cuyo lockfile tiene cambios sin confirmar se deja para ti. Eliminar dependencias nunca toca tu código fuente. Lo que LightMac elimina va a la Papelera, y Deshacer lo devuelve. Consulta [Qué limpia LightMac](/es/safety/).

Las propias cachés de los gestores de paquetes son distintas y se vacían por separado: [cachés de npm, pnpm y Yarn](/es/folders/npm-pnpm-yarn-caches/). Otra caché que se llena mientras trabajas es [la de Homebrew](/es/folders/homebrew-cache/). La espera de cada una está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- npm, [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci). Requiere un lockfile, elimina el `node_modules` existente, da error ante una discrepancia.
- pnpm, [Symlinked node_modules structure](https://pnpm.io/symlinked-node-modules-structure). Los archivos son enlaces duros al almacén.
