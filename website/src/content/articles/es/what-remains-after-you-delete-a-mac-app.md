---
title: Qué queda tras eliminar una app de Mac
description: Arrastrar una app de Mac a la Papelera elimina la app. Las preferencias, los archivos de soporte, los ítems de inicio de sesión y un registro de Homebrew pueden quedarse. Esto es lo que comprobar primero.
date: 2026-12-10
updated: 2026-12-24
---

Arrastrar una app de Mac a la Papelera elimina la app. [Apple dice](https://support.apple.com/en-us/102610) que un desinstalador que vino con la app es mejor, porque también puede eliminar ítems de inicio de sesión y archivos guardados en otro sitio. Sin uno, las preferencias, los archivos de soporte y a veces un registro de un gestor de paquetes se quedan. Una carpeta que solo comparte el nombre de la app puede pertenecer a otra app.

## ¿Arrastrar una app a la Papelera la desinstala?

Cierra la app primero. Si trajo un Uninstaller, o un comando de desinstalación dentro de la app, [la página de Apple](https://support.apple.com/en-us/102610) (actualizada el 8 de junio de 2026) dice que uses eso. Es la ruta que sabe de ítems de inicio de sesión, extensiones y datos guardados fuera de la app.

Si no hay desinstalador, arrastra la app a la Papelera, o elige Archivo > Mover a la Papelera. Eso elimina la app. No elimina los documentos que creaste con ella, y no cancela una suscripción que compraste dentro de ella. El espacio en disco vuelve cuando vacías la Papelera, que es un paso aparte. Aun así puedes devolver la app hasta entonces.

Las apps que macOS necesita, como Correo, Música y las demás que Apple enumera, no se pueden eliminar así. Tampoco nada en la carpeta Sistema.

## ¿Dónde dejan archivos las apps de Mac?

macOS espera que una app guarde sus archivos de trabajo fuera de la propia app, bajo `~/Library`. Después de que la app desaparece, esas carpetas siguen ahí:

| Carpeta | Qué suele haber en ella | Antes de eliminarla |
| --- | --- | --- |
| `Caches` | Archivos que la app puede reconstruir | Razonable cuando estás seguro de que no reinstalarás mañana |
| `Preferences` | Un `.plist` nombrado con el bundle id de la app | Tus ajustes. Que desaparezcan significa que la siguiente instalación empieza de cero |
| `Application Support` | Bases de datos, descargas y a veces la única copia de tu trabajo | Ábrela. No elimines la carpeta porque el nombre parezca correcto |
| `Containers` | Los archivos privados de una app con sandbox | Coincide el bundle id, no un nombre corto |
| `Group Containers` | Archivos compartidos por varias apps de un mismo desarrollador | Déjala si aún usas alguna de esas apps |
| `LaunchAgents` | Un ayudante que aún puede arrancar al iniciar sesión | La app ha desaparecido. El ayudante puede que no |
| `Logs`, Saved Application State | Pequeños archivos de diagnóstico y posiciones de ventanas | Poco riesgo. Aun así, nombra el archivo antes de que se mueva |

El bundle id es el nombre fiable. El de Spotify es `com.spotify.client`, no "Spotify". Una búsqueda del nombre corto también encontrará carpetas que solo contienen esas letras.

## Un nombre corto se lleva la app equivocada

macOS no guarda una lista de qué archivos pertenecen a qué app. Los emparejadores comparan nombres y bundle ids, y esa comparación falla de formas corrientes.

En un [hilo del 18 de diciembre de 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/) sobre qué desinstalador elimina más, alguien escribió que eliminar Zed, el editor, también había recogido archivos de Zen, el navegador. Los nombres difieren en una letra. Más coincidencias significa más oportunidades de llevarse a un vecino.

LightMac guarda una confianza en cada resto y retiene un archivo cuando otra app instalada aún lo usa. Un archivo compartido se muestra. No está marcado. Un contenedor de grupo que una segunda app del mismo desarrollador aún necesita es de ese tipo de archivo.

## ¿Por qué Homebrew aún enumera una app que eliminé?

Si instalaste la app con Homebrew, arrastrarla a la Papelera deja el registro propio de Homebrew, normalmente bajo `Caskroom`. Mientras esa carpeta permanezca, `brew list --cask` aún muestra la app, y un enlace en el directorio bin puede apuntar a un archivo que ya no está.

Ese registro pertenece a la Papelera con la app solo cuando es solo de esta app. Si el cask también instaló una app que aún usas, el registro se queda. LightMac sigue ese reparto. Ofrece la carpeta Caskroom cuando el recibo, los enlaces y la ruta de la app nombran todos a esta app y nada más, y retiene la carpeta cuando una app hermana sigue instalada. No ejecuta `brew uninstall --zap`. Ese comando elimina para siempre, más allá de la Papelera, y más allá de archivos retenidos porque otra app aún los necesitaba.

`brew list --cask` solo lee. Es la comprobación, no la limpieza.

## Qué comprobar en una fila

Cuatro preguntas, en orden.

La ruta nombra el bundle id de esta app, o una carpeta que claramente es solo suya. Un nombre corto, o `Contents`, no basta.

Ninguna otra app instalada usa la carpeta. Los contenedores de grupo y una segunda app del mismo instalador fallan en esto.

El archivo no es tu trabajo con el nombre de la app. Una base de datos dentro de Application Support puede ser la única copia de una biblioteca. Ese caso está en [Qué nunca debe eliminar un limpiador de Mac](/es/articles/what-a-mac-cleaner-must-never-delete/).

Va a la Papelera, no directamente fuera del disco. Vacías la Papelera después, cuando las demás apps se hayan iniciado.

Los ítems de inicio de sesión que quedan son los mismos restos en otra lista. Cómo ver qué sigue arrancando con el Mac está en [Qué arranca con tu Mac además de Apple](/es/articles/what-starts-with-your-mac-besides-apple/).

## Fuentes

- Apple, [Delete or uninstall apps on Mac](https://support.apple.com/en-us/102610). Actualizado el 8 de junio de 2026. Usa el desinstalador propio de la app cuando lo tenga. Arrastrar a la Papelera no elimina los documentos que creaste ni cancela una suscripción.
- r/macapps, [which uninstaller removes the most files, 18 de diciembre de 2025](https://www.reddit.com/r/macapps/comments/1ppyx7u/which_app_uninstaller_removes_the_most_files/). Eliminar Zed también recogió Zen.
