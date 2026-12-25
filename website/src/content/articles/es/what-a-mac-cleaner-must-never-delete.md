---
title: Qué nunca debe eliminar un limpiador de Mac
description: Un limpiador de Mac debe nombrar cada archivo, decir quién es su dueño y moverlo a la Papelera. Las fotos, las claves, el correo y una base de datos disfrazada de caché se quedan.
date: 2026-12-10
updated: 2026-12-24
---

Las fotos, el correo, las claves y los almacenes de contraseñas no son basura. Una carpeta llamada Cache no es una caché cuando contiene una base de datos. La prueba es aburrida: el limpiador tiene que nombrar el archivo y decir quién es su dueño. Una cifra en gigabytes sin una ruta junto a ella no es razón para eliminar nada. Los archivos eliminados van a la Papelera.

## Archivos que un limpiador tiene que rechazar

La propia guía de almacenamiento de Apple traza la línea. Datos del sistema es una fila de resto: registros, cachés, archivos de memoria virtual, fuentes, archivos de soporte de apps, complementos. [No puedes gestionar esa categoría.](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac) Gestionas tus propios archivos en Finder, o en la app que los creó. Un limpiador que ofrece "Datos del sistema" como un bloque marcado único ya ha pasado esa línea, porque no puede decirte qué archivo significa. El mapa de esa fila está en [Qué son los Datos del sistema en tu Mac y cómo reducirlos](/es/articles/what-system-data-on-your-mac-is-made-of/).

La Papelera es una regla distinta, del artículo de almacenamiento de Apple más que del párrafo de Datos del sistema. Mover un archivo ahí [no libera el espacio](https://support.apple.com/en-us/102624) hasta que la vacías. Molesto, si querías los gigabytes ahora. Es también por qué puedes devolver el archivo. Una herramienta que elimina directamente puede afirmar el espacio de inmediato, y entonces no hay nada que restaurar.

Estos se quedan, aunque un análisis los haya encontrado. La lista es la que usa la guarda de eliminación de LightMac. Se comprueba cuando se hace el plan, y de nuevo justo antes de que nada se mueva. Si el archivo cambió entre medias, se queda. Si la lista de archivos abiertos no se puede leer, nada se mueve.

| Deja esto en paz | Por qué |
| --- | --- |
| Documentos, Escritorio, Imágenes, Música, Películas, Público | Son tus archivos. Un limpiador que los ofrece apunta a lo equivocado. |
| Bibliotecas de Fotos, Música, TV e iMovie, estén donde estén | Una `.photoslibrary` es la biblioteca, aunque no esté dentro de Imágenes. |
| Correo, Mensajes, calendarios, contactos y datos de cuentas | Viven bajo `~/Library` y parecen técnicos. Son el correo y los mensajes. |
| Llaveros, `~/.ssh`, `~/.gnupg`, almacenes de contraseñas, `~/.aws`, `~/.kube` | Así es como inicias sesión. Perder eso no es reconstruir una caché. |
| Copias de seguridad de iPhone e iPad | `~/Library/Application Support/MobileSync` es una copia del teléfono. |
| iCloud Drive y Almacenamiento en la nube | Estas carpetas son lo que macOS está sincronizando. |
| Perfiles de navegador | Historial, inicios guardados, marcadores. Dentro de ellos, solo las carpetas que son realmente cachés (Cache, Code Cache, GPUCache y la caché de service worker) son juego limpio. |
| La Papelera | Vaciarla es una decisión aparte. Una limpieza no puede tomarla. |
| `/System`, `/usr`, `/bin`, `/sbin`, `/etc` | Eso es macOS. |

Todo fuera de tu carpeta personal, incluido `/Library` y `/Applications`, queda también fuera de una limpieza con un clic. La única excepción son tus propios archivos temporales, que macOS guarda en `/var/folders`. Desinstalar una app es otro trabajo, y aun así tiene que nombrar cada resto.

## ¿Es seguro eliminar ~/Library/Caches?

Sí, para una app que no se está ejecutando. `~/Library/Caches` sí es una caché. Apple la trata así, y se supone que una app sobrevive a perderla. El primer inicio después es más lento. Ese es todo el coste. Cambiaste espacio en disco por una espera. La página de Apple sobre un Mac lento enumera un disco lleno, la memoria, una app que no cabe en la máquina, apps en ejecución y Utilidad de Discos. [Un limpiador no está en la lista.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac)

`~/Library/Application Support` es distinto. Las apps guardan ahí bases de datos. Una carpeta con "Cache" en el nombre, sentada junto a un archivo SQLite, un archivo Realm, una base de datos KeePass (`.kdbx`) o una tabla LevelDB (`.ldb`, que es como muchas apps Electron guardan sus propios datos), no es seguro barrerla por el nombre.

LightMac deja esa carpeta para que decidas tú. Se muestra. No está marcada. Si el análisis no puede leer toda la carpeta, o la carpeta es demasiado grande para terminar de comprobarla, ocurre lo mismo: se queda sin marcar. Adivinar "probablemente bien" es como un almacén de correo o un historial de chat acaba llamado basura.

Las imágenes de disco y los paquetes instaladores reciben el mismo tratamiento cuando están fuera de `~/Library`: `.dmg`, `.pkg`, `.sparsebundle`, `.ipsw`, y el resto. Un paquete puede ser una descarga que puedes volver a obtener. También puede ser la única copia de algo que construiste. La limpieza con un clic no puede elegir.

Dos más que la gente se encuentra en un Mac de desarrollador, y que no pertenecen a ese mismo clic. Una carpeta de proyecto con cambios git sin confirmar se queda para que elijas tú. También los modelos locales de IA (Ollama, LM Studio, una caché de Hugging Face). Son grandes, pueden descargarse de nuevo, y aun así no son registros. Los árboles viejos de `node_modules` son una lista aparte, con su propio botón, porque un lockfile ausente significa que puede que no vuelvan.

## ¿Cómo sé si un limpiador de Mac es seguro?

Mira una fila.

Una ruta que reconoces es un comienzo. Una razón es la siguiente línea: caché que vuelve a crecer, instalador de una app que ya tienes, resto de una app que ya no está. "Basura del sistema" y "200 GB de desorden" no son razones. Son la categoría que Apple ya te dijo que no gestionaras como categoría.

Nada en esa lista debería estar marcado por ti si perderlo costara datos reales. Los registros, los archivos temporales y las cachés sin nada que reconstruir sí pueden estarlo. Los archivos que puede que aún quieras, no. La limpieza con un clic de LightMac se lleva los elementos sin uso, y la app marca además las cachés usadas hace poco que vuelven solas. Los elementos de revisión están en una segunda lista. La abres. Los marcas. El botón que ya pulsaste no los incluye.

Luego mira adónde va el archivo. La Papelera, con una forma de devolverlo, es el mínimo.

Vaciar una caché real te devuelve espacio en disco. La app gasta luego tiempo reconstruyendo esa caché. No hace el Mac más rápido. Si la máquina va lenta y el disco está medio vacío, la causa es una de las comprobaciones en [¿Por qué mi Mac va lento?](/es/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## Fuentes

- Apple, [Change Storage settings on Mac](https://support.apple.com/guide/mac-help/change-storage-settings-mchl3d437fbc/mac). Datos del sistema "no se pueden gestionar" como categoría.
- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Actualizado el 16 de octubre de 2026. La Papelera retiene los bytes hasta que la vacías.
- Apple, [If your Mac runs slowly](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
