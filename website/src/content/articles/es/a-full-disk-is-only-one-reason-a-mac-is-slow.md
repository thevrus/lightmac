---
title: ¿Por qué mi Mac va lento? Un disco lleno es solo una razón
description: Un Mac lento tiene una lista de causas, y un limpiador no está en ella. Cómo distinguir un disco lleno de la presión de memoria, los ítems de inicio de sesión, Spotlight y una máquina virtual.
date: 2026-12-10
updated: 2026-12-11
---

Apple nombra cinco razones por las que un Mac funciona lento. Un limpiador no está entre ellas. Muy poco espacio en el disco de arranque, una app que necesita más memoria, una app que no cabe en este Mac, aplicaciones abiertas o un problema con el disco. Vaciar una caché devuelve espacio en disco. La app reconstruye la caché la próxima vez que se abre.

## Qué comprobación coincide con la lentitud

Haz una cosa que puedas repetir: abre el mismo proyecto, cambia entre las mismas aplicaciones, carga el mismo archivo. Luego combina lo que ves.

| Qué notas | Mira aquí | Qué dice Apple que hagas |
| --- | --- | --- |
| El almacenamiento está casi lleno, y guardar o instalar se atasca | Ajustes del Sistema, General, Almacenamiento | Mueve archivos a otro disco, o elimina los archivos que ya no necesitas |
| Cambiar de app se traba, y el gráfico de Memoria está amarillo o rojo | Monitor de Actividad, Memoria | Cierra una app que no estés usando. Rojo significa que el Mac necesita más RAM |
| El primer minuto tras iniciar sesión es la parte lenta | Ítems de inicio de sesión y extensiones | Desactiva los ítems que no quieras. Mantén Shift una vez para iniciar sesión sin ellos |
| Spotlight dice Indexando, y los ventiladores o el disco siguen ocupados | La ventana de Spotlight (Comando-Espacio) | Déjalo. En un disco grande esto puede llevar horas, o días |
| Un programa está ocupado, y Docker u otra máquina virtual está abierto | Monitor de Actividad, CPU | Cierra ese programa cuando termines con él |

Las filas siguientes son esas comprobaciones, con la parte que un limpiador no puede ver.

## ¿Un disco lleno ralentiza un Mac?

Sí, cuando el disco de arranque está casi lleno. [Apple pone el disco de arranque primero.](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac) Si no tiene suficiente espacio libre, mueve archivos a otro sitio y elimina lo que ya no necesites. Los ajustes de almacenamiento también pueden ofrecer guardar archivos en iCloud y señalar archivos grandes. Apple no publica un porcentaje que cuente como "suficiente". Un disco de 256 GB y un disco de 2 TB no son el mismo problema con el mismo porcentaje de llenado.

Este es el único lugar donde espacio y velocidad se encuentran. [La memoria swap es espacio del disco de arranque](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) que se usa para mover datos fuera de la RAM y de vuelta. Un Mac que va justo de memoria y justo de espacio en disco no tiene dónde poner esos datos. Hacer hueco entonces sí acelera la máquina, porque la limitación era el disco.

Vacía la Papelera si cuentas con esos bytes. Hasta que lo hagas, [siguen usándose.](https://support.apple.com/en-us/102624) Qué no debes eliminar mientras haces ese hueco está en [Qué nunca debe eliminar un limpiador de Mac](/es/articles/what-a-mac-cleaner-must-never-delete/).

## ¿Liberar RAM hace un Mac más rápido?

No. Apple dice que la memoria libre no hace, por sí sola, un Mac más rápido. Abre el Monitor de Actividad, haz clic en Memoria y lee el gráfico de abajo antes que cualquier otra cifra. [La lectura de Apple:](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac)

- Verde: el Mac está usando su RAM de forma eficiente.
- Amarillo: puede que acabe necesitando más RAM.
- Rojo: necesita más RAM.

La misma guía dice que la memoria libre o sin usar no hace, por sí sola, el ordenador más rápido. macOS obtiene su rendimiento usando la memoria que tiene. Los Archivos en caché son archivos guardados en memoria por lo demás sin usar para que reabrir una app sea más rápido. Se quedan hasta que algo los sobrescribe.

Una utilidad que "libera RAM" está tirando esos archivos en caché. La cifra sube. El siguiente inicio paga el coste que Apple intentaba evitar. Cierra la app que de verdad es grande. Si la presión sigue en rojo para el trabajo que haces cada día, el Mac necesita más memoria, o menos trabajo a la vez. En Apple silicon por lo general no puedes añadir RAM después. La página de Apple dice que mantengas Opción, abras Información del Sistema, hagas clic en Memoria y leas Memoria actualizable.

La pantalla Mi Mac de LightMac usa la misma señal del kernel, en tres palabras. Normal: hay espacio de sobra para las apps que tienes abiertas. Ocupado: macOS está apretando la memoria para seguir el ritmo, y todavía no hay nada que hacer. Justo: las apps pueden ralentizarse, y cerrar unas pocas ayuda. No vacía la memoria por ti.

## ¿Por qué mi Mac va lento justo después de iniciar sesión?

Un Mac que va lento durante el primer minuto y luego fino suele seguir abriendo lo que le pediste abrir. Los ítems de inicio de sesión son aplicaciones, documentos, carpetas y servidores. La Actividad en segundo plano de las apps es la lista de apps autorizadas a trabajar mientras no están abiertas: comprobar actualizaciones, sincronizar.

Ambas listas están en Ajustes del Sistema, General, [Ítems de inicio de sesión y extensiones.](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac) Elimina un ítem de inicio de sesión seleccionándolo y haciendo clic en el botón de eliminar. Para probar un inicio de sesión sin ninguno, [mantén Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) mientras haces clic en Iniciar sesión, o mantén Shift durante la barra de progreso de arranque si nunca ves la ventana de inicio de sesión. Suelta Shift cuando aparezca el escritorio. Ese salto vale para un inicio de sesión. No cambia la lista. Los launch agents, los demonios y los restos de aplicaciones eliminadas son una lista aparte, en [Qué arranca con tu Mac además de Apple](/es/articles/what-starts-with-your-mac-besides-apple/).

LightMac puede mostrar qué arranca con el Mac, incluidos restos de aplicaciones que ya eliminaste. La lista es de solo lectura. Desactivar un ítem sigue siendo esa pantalla de Ajustes del Sistema.

## ¿La indexación de Spotlight está ralentizando mi Mac?

Spotlight construye un índice privado en el Mac. [La página de Apple](https://support.apple.com/en-us/102321), actualizada el 25 de agosto de 2026, dice que la indexación se ejecuta cuando configuras el Mac por primera vez, tras una actualización de software, y a medida que cambian los datos: una app nueva, correo nuevo, mensajes nuevos. Con muchos datos puede llevar horas, o días. Las actualizaciones posteriores son más rápidas. Termina antes cuando no estás usando el Mac, está conectado a la corriente y está en Wi-Fi o Ethernet.

Mientras eso ocurre, pulsa Comando-Espacio. Una línea de indexación en la parte superior de la ventana de Spotlight significa que este es el trabajo. Déjalo.

Una carpeta que cambia todo el día mantiene el índice actualizándose, porque Apple dice que el índice se actualiza a medida que cambian los datos. La salida de compilación y las carpetas de dependencias son de ese tipo de carpeta. Qué vuelve y qué no está en [Archivos de desarrollador en un Mac: qué puedes eliminar y qué vuelve](/es/articles/what-developer-files-on-a-mac-come-back/). La lentitud pertenece al trabajo que las reescribe, no a una caché que puedas tirar.

Los primeros minutos tras iniciar sesión son fáciles de leer mal. Howard Oakley registró los procesos de Spotlight durante unos 11 minutos tras iniciar sesión en un Mac mini M4 Pro con macOS 26.2, el 10 de febrero de 2026, y encontró el tramo ocupado principalmente en los núcleos de eficiencia, con los análisis diarios de XProtect y una copia inicial de Time Machine en la misma ventana. [Sus notas están aquí.](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/) Una ráfaga de `mdworker` justo después de iniciar sesión no es, por sí sola, un índice roto.

## ¿Docker ralentiza un Mac?

Puede, mientras su máquina virtual está en marcha. Docker Desktop en un Mac ejecuta contenedores dentro de una máquina virtual Linux. [Sus ajustes](https://docs.docker.com/desktop/settings-and-maintenance/settings/) asignan por defecto a esa VM la mitad de la memoria del Mac. El Monitor de Actividad muestra entonces un proceso para todo el invitado. No ves la base de datos de dentro como su propia fila.

[Resource Saver](https://docs.docker.com/desktop/use-desktop/resource-saver/) está activado por defecto. Cuando no ha habido contenedores en marcha durante un periodo (5 minutos salvo que lo hayas cambiado), Docker detiene la VM. Docker dice que esto reduce el uso de CPU y memoria del host en 2 GB o más. Un icono de luna en el icono de estado de Docker significa que la VM está detenida. Los comandos que arrancan un contenedor la despiertan, y el primero tarda unos 3 a 10 segundos.

Si Resource Saver está desactivado, o un contenedor sigue en marcha, la VM permanece activa y el Mac gasta esa memoria aunque no mires Docker. Cierra Docker Desktop cuando el trabajo haya terminado. Esa es la corrección de velocidad. Eliminar la imagen de disco de Docker es un acto distinto y destructivo: [la FAQ de Docker para Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/) dice que bajar el tamaño máximo de la imagen de disco elimina la imagen, y con ella cada contenedor e imagen. Otras herramientas también informan del tamaño máximo de ese archivo, no del espacio que está usando. Cómo se separan esos números de almacenamiento está en [Por qué el almacenamiento del Mac sigue lleno después de eliminar archivos](/es/articles/why-mac-storage-numbers-disagree/).

## ¿Limpiar un Mac lo hace más rápido?

Solo cuando el disco estaba demasiado lleno. Una limpieza devuelve espacio en disco, cuando los archivos eran cachés reales, registros viejos o instaladores que puedes descargar de nuevo. Devuelve velocidad solo en el caso anterior, donde el disco de arranque estaba demasiado lleno para trabajar. Un Mac con el disco medio vacío y un gráfico de Memoria en rojo no se hace más rápido porque un limpiador eliminara `~/Library/Caches`. Obtiene un siguiente inicio más lento de las apps cuyas cachés eliminaste.

Encuentra qué fila de la tabla coincide con el Mac que tienes delante. Cambia esa única cosa. Repite la misma tarea. Si nada cambió, esa fila era la causa equivocada.

## Fuentes

- Apple, [If your Mac runs slowly](https://support.apple.com/guide/mac-help/if-your-mac-runs-slowly-mchlp1731/mac).
- Apple, [View memory usage in Activity Monitor](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac). Swap, archivos en caché y el gráfico de Presión de memoria.
- Apple, [Check if your Mac needs more RAM](https://support.apple.com/guide/activity-monitor/check-if-your-mac-needs-more-ram-actmntr34865/mac). Verde, amarillo y rojo, y la nota de que la memoria libre no significa por sí sola un Mac más rápido.
- Apple, [Free up storage space on Mac](https://support.apple.com/en-us/102624). Actualizado el 16 de octubre de 2026.
- Apple, [Login Items & Extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).
- Apple, [Open items automatically when you log in](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). El salto con la tecla Shift.
- Apple, [About Spotlight indexing](https://support.apple.com/en-us/102321). Actualizado el 25 de agosto de 2026.
- Howard Oakley, [In the background: Spotlight indexing](https://eclecticlight.co/2026/02/10/in-the-background-spotlight-indexing/), 10 de febrero de 2026.
- Docker Docs, [Change your Docker Desktop settings](https://docs.docker.com/desktop/settings-and-maintenance/settings/). El límite de memoria por defecto es la mitad de la memoria del host.
- Docker Docs, [Resource Saver mode](https://docs.docker.com/desktop/use-desktop/resource-saver/).
- Docker Docs, [FAQs for Docker Desktop for Mac](https://docs.docker.com/desktop/troubleshoot-and-support/faqs/macfaqs/). La imagen de disco, y qué elimina bajar su tamaño máximo.
