---
title: "¿Puedo eliminar ~/.gradle, ~/.cargo y ~/.m2? Qué contiene cada uno"
description: En su mayor parte, sí. Las cachés de descarga de Gradle, Cargo y Maven se reconstruyen en la siguiente compilación, pero ~/.cargo/bin contiene herramientas que instalaste. Esto es lo que es cada carpeta.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: Sí, las cachés que hay dentro. No ~/.cargo/bin, y no archivos de configuración como ~/.m2/settings.xml o los scripts de inicio de Gradle.
comesBack: Las dependencias se descargan de nuevo en la siguiente compilación, así que la primera compilación después es lenta y necesita la red.
lightmac: Limpiar en la app se lleva las cachés de Gradle, Maven y Cargo, también las usadas hace poco. Un CARGO_TARGET_DIR compartido es siempre decisión tuya.
---

En su mayor parte, sí. `~/.gradle`, `~/.cargo` y `~/.m2` contienen cada uno una caché de descargas que la herramienta de compilación vuelve a llenar en la siguiente compilación. Cada uno contiene también algo que no es una caché: la carpeta `bin` de Cargo tiene programas que instalaste, y el `settings.xml` de Maven y los scripts de inicio de Gradle son configuración. Elimina las carpetas de caché, no todo el directorio.

## ¿Qué hay en ~/.gradle?

Este es el hogar de usuario de Gradle, y la [documentación de Gradle](https://docs.gradle.org/current/userguide/directory_layout.html) dice que `GRADLE_USER_HOME` puede moverlo. Contiene:

| Carpeta | Qué es |
| --- | --- |
| `caches` | Dependencias descargadas y otras cachés |
| `wrapper/dists` | Versiones de Gradle descargadas por los wrappers de los proyectos |
| `jdks` | JDK descargados para toolchains |
| `daemon` | Registro y registros del demonio |
| `init.d` | Tus scripts de inicio globales. Consérvalos. |
| `gradle.properties` | Tus ajustes globales, a menudo con credenciales. Consérvalos. |

Gradle ya hace limpieza. Según su documentación, las versiones wrapper lanzadas sin uso se conservan 30 días y las versiones snapshot 7, y la caché de dependencias descarta artefactos sin uso durante más de 30 días. La limpieza se ejecuta en segundo plano cuando el demonio se detiene, como máximo una vez cada 24 horas. Cambias la retención en un script de inicio bajo `init.d`, por ejemplo `cache-settings.init.gradle.kts`, con ajustes como `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, y `cleanup = Cleanup.DISABLED` la desactiva. Gradle dice que la limpieza de la caché solo se puede configurar mediante scripts de inicio. Tras un vaciado manual, una compilación ejecutada con `--offline` falla si un módulo no está en caché.

## ¿Qué hay en ~/.cargo?

La [carpeta principal](https://doc.rust-lang.org/cargo/guide/cargo-home.html) de Cargo contiene:

| Carpeta | Qué es |
| --- | --- |
| `bin` | Programas instalados con `cargo install` o `rustup`. No es una caché. |
| `config.toml`, `credentials.toml` | Tus ajustes de Cargo y tokens de registro. Consérvalos. |
| `registry/index` | Metadatos de los crates de un registro |
| `registry/cache` | Archivos `.crate` descargados |
| `registry/src` | Esos archivos, descomprimidos |
| `git/db`, `git/checkouts` | Dependencias git |

El libro de Cargo dice que en teoría puedes eliminar cualquier parte de la caché, y Cargo restaurará las fuentes descomprimiendo un archivo, haciendo checkout de un repo o descargando de nuevo. Cargo también se limpia solo. Rastrea el uso de la caché global y elimina archivos descargados no usados durante 3 meses y archivos que puede regenerar sin red tras 1 mes. Esa comprobación se ejecuta como máximo una vez al día por defecto, y `cache.auto-clean-frequency` (o `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) la cambia. No se ejecuta sin conexión. La salida de compilación en la carpeta `target` de un proyecto no se rastrea: `cargo clean` la elimina, y `cargo clean -n` muestra qué eliminaría eso.

## ¿Qué hay en ~/.m2?

El repositorio local de Maven es `~/.m2/repository` por defecto, como documenta [`localRepository`](https://maven.apache.org/settings.html). Maven dice que guarda en caché las descargas remotas y contiene artefactos que compilaste localmente y no has publicado. Su guía dice que no necesitas gestionarlo, "except clean it out if you are short on disk space". El problema es la segunda parte. Un artefacto que compilaste con `mvn install` y nunca publicaste solo existe ahí, así que mira antes de eliminar la carpeta. Junto a él, `~/.m2/settings.xml` y `settings-security.xml` contienen tus ajustes y contraseñas cifradas; no forman parte del repositorio y deben quedarse.

Para un vaciado más acotado, el objetivo [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) del plugin de dependencias elimina las dependencias del proyecto actual del repositorio local:

```
mvn dependency:purge-local-repository -DreResolve=false
```

Por defecto vuelve a resolverlas tras eliminarlas, y `-DreResolve=false` desactiva eso. Fuera de un proyecto, `-DmanualInclude=group:artifact` nombra qué eliminar.

## ¿Cómo compruebo primero los tamaños?

Estos solo leen:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Luego `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` muestra las partes que se pueden ir. Ninguna de estas carpetas existía en el Mac que medimos, así que no tenemos ningún tamaño que citar.

## Qué hace LightMac con estas cachés

Limpiar en la app se lleva `~/.gradle/caches`, `native`, `wrapper/dists` y `jdks`, el `~/.m2/repository` y `wrapper/dists` de Maven, y el `registry` (cache, src, index) y `git` de Cargo, también si se usaron hace poco. La orden `clm` espera a que lleven 3 días sin uso. La excepción es un `~/.m2/repository` con tus propias compilaciones locales (ver abajo). Los registros del demonio de Gradle de más de 7 días cuentan como basura. Un `CARGO_TARGET_DIR` compartido entre proyectos es siempre decisión tuya. Nunca toca `~/.cargo/bin`. Todo lo eliminado va a la Papelera, y Deshacer lo devuelve. Consulta [Qué limpia LightMac](/es/safety/).

Las compilaciones locales no publicadas de Maven son lo único en estas carpetas que una descarga no puede sustituir. Si `~/.m2/repository` contiene algo que puso ahí `mvn install` o `publishToMavenLocal`, LightMac pone la carpeta entera en revisión y nunca la marca. Si solo contiene descargas, se trata como las demás cachés. Relacionado: [cachés de npm, pnpm y Yarn](/es/folders/npm-pnpm-yarn-caches/) y [la caché de Homebrew](/es/folders/homebrew-cache/). La espera de cada una está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/).

## Fuentes

- Gradle, [Gradle User Home directory](https://docs.gradle.org/current/userguide/directory_layout.html) y [Dependency caching](https://docs.gradle.org/current/userguide/dependency_caching.html). Estructura, valores de retención por defecto, ajustes de scripts de inicio, `--offline`.
- Cargo, [Cargo Home](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Configuration: cache](https://doc.rust-lang.org/cargo/reference/config.html) y [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Carpetas, edades y frecuencia de limpieza automática.
- Maven, [Introduction to repositories](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Settings](https://maven.apache.org/settings.html) y [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
